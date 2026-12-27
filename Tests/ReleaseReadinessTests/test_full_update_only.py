import base64
import hashlib
import json
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from xml.etree import ElementTree as ET
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Tools/ReleaseReadiness"))
from automatic_updates import SPARKLE_NAMESPACE as NS
from delta_updates import delta_assets
from full_update_only import base_inventory, digest, validate_receipt, verify_archive_identity, verify_feed

class FullUpdateOnlyTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.p = Path(self.tmp.name)
        self.old = self.p / "previous.xml"
        self.new = self.p / "generated.xml"
        self.receipt = self.p / "receipt.json"
        self.update_dir = self.p / "updates"
        self.update_dir.mkdir()
        self.commit = "a"*40
        self.pubkey = base64.b64encode(b"k"*32).decode()
        self.signature = base64.b64encode(b"s"*64).decode()
        self.archive = self.update_dir / "UltimateLemmings-3.6-build132.zip"
        with zipfile.ZipFile(self.archive,"w") as z:
            z.writestr("Ultimate Lemmings.app/Contents/Info.plist", plistlib.dumps({
                "CFBundleVersion":"132", "CFBundleShortVersionString":"3.6","SUPublicEDKey":self.pubkey,
                "CFBundleIdentifier":"test.bundle"}))
        def item(build, version, length, delta=False):
            d = f'<sparkle:deltas><enclosure url="https://old.invalid/{build}.delta" sparkle:edSignature="{self.signature}" sparkle:deltaFrom="{build-1}" length="10"/></sparkle:deltas>' if delta else ""
            return f'<item><sparkle:version>{build}</sparkle:version><sparkle:shortVersionString>{version}</sparkle:shortVersionString><description>Prior notes {build}</description><enclosure url="https://github.com/ErikVeland/Lemmings/releases/download/v{version}/UltimateLemmings-{version}-build{build}.zip" length="{length}" sparkle:edSignature="{self.signature}"/>{d}</item>'
        self.olditems = [item(b,"3.5" if b==131 else "3.4",100,True) for b in range(131,126,-1)]
        self.newitem = item(132,"3.6",self.archive.stat().st_size)
        self.wrap = lambda rows: f'<rss xmlns:sparkle="{NS}"><channel>'+''.join(rows)+'</channel></rss>'
        self.old.write_text(self.wrap(self.olditems))
        self.new.write_text(self.wrap([self.newitem,*self.olditems]))
        self.receipt_data = {"schemaVersion":1,"mode":"full-update-only",
          "reason":"approved-storage-cleanup-original-bases-unavailable","sourceCommit":self.commit,
          "targetBuild":132,"previousFeedSHA256":digest(self.old),
          "missingBases":base_inventory(ET.parse(self.old).findall("./channel/item"),132),
          "searchedDirectories":[str(self.update_dir.resolve())]}
        self.save()
    def save(self):
        self.receipt.write_text(json.dumps(self.receipt_data))
    def check(self):
        return verify_feed(self.receipt,self.old,self.new,132,commit=self.commit,directory=self.update_dir)
    def test_explicit_full_only_is_qualified_but_default_strict(self):
        with self.assertRaisesRegex(ValueError,"Missing deltas"):
            delta_assets(self.new,132,self.update_dir)
        self.assertEqual(delta_assets(self.new,132,self.update_dir,full_only_receipt=self.receipt,
                                      previous_feed=self.old,commit=self.commit),[])
        self.assertEqual(verify_archive_identity(self.check(),self.archive,"3.6",132,self.pubkey,"test.bundle"),b"s"*64)
    def test_reject_missing_wrong_or_partial_receipt(self):
        for field,value in [("targetBuild",133),("sourceCommit","b"*40),("mode","skip"),("reason","other"),
                            ("missingBases",self.receipt_data["missingBases"][:4]),("previousFeedSHA256","0"*64),
                            ("searchedDirectories",[])]:
            with self.subTest(field=field):
                old=self.receipt_data[field]; self.receipt_data[field]=value;self.save()
                with self.assertRaises(ValueError): self.check()
                self.receipt_data[field]=old
        self.save();self.receipt.unlink()
        with self.assertRaises(ValueError): self.check()
    def test_reject_history_or_mixed_assets(self):
        for rows in [[self.newitem,*self.olditems[:-1]],[self.newitem,*reversed(self.olditems)],
                     [self.newitem,self.olditems[0].replace("Prior notes","Altered"),*self.olditems[1:]],
                     [self.newitem.replace("</item>","<sparkle:deltas/></item>"),*self.olditems],
                     [self.newitem,self.newitem,*self.olditems]]:
            self.new.write_text(self.wrap(rows))
            with self.assertRaises(ValueError): self.check()
        self.new.write_text(self.wrap([self.newitem,*self.olditems]))
        f=self.update_dir/"stale.delta";f.write_bytes(b"bad")
        with self.assertRaisesRegex(ValueError,"delta assets"): self.check()
        f.unlink()
        f=self.update_dir/self.receipt_data["missingBases"][0]["archive"];f.write_bytes(b"reappeared")
        with self.assertRaisesRegex(ValueError,"present"): self.check()
    def test_reject_wrong_version_length_key_signature_and_bundle(self):
        item=self.check()
        for args in [("3.5",132,self.pubkey,"test.bundle"),("3.6",132,self.pubkey,"other"),
                     ("3.6",132,base64.b64encode(b"q"*32).decode(),"test.bundle")]:
            with self.assertRaises(ValueError): verify_archive_identity(item,self.archive,*args)
        item.find("enclosure").set(f"{{{NS}}}edSignature","bad")
        with self.assertRaisesRegex(ValueError,"Malformed"): verify_archive_identity(item,self.archive,"3.6",132,self.pubkey,"test.bundle")
        item=self.check();item.find("enclosure").set("length","1")
        with self.assertRaisesRegex(ValueError,"length"): verify_archive_identity(item,self.archive,"3.6",132,self.pubkey,"test.bundle")

if __name__ == "__main__":
    unittest.main()
