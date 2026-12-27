import base64, copy, importlib.util, pathlib, unittest

spec = importlib.util.spec_from_file_location('mac_download', pathlib.Path(__file__).with_name('mac-download.py'))
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

class MacDownloadTests(unittest.TestCase):
    def setUp(self):
        self.full = 'https://github.com/ErikVeland/Lemmings/releases/download/v3.6/UltimateLemmings-3.6-build132.zip'
        self.slim = self.full.removesuffix('.zip') + '-slim.zip'
        self.latest = (132,'3.6',self.full,2097787976)
        self.release = {'tag_name':'v3.6','draft':False,'prerelease':False,'assets':[
            {'name':self.full.rsplit('/',1)[-1],'browser_download_url':self.full,'state':'uploaded',
             'size':2097787976,'digest':'sha256:'+'c'*64},
            {'name':self.slim.rsplit('/',1)[-1],'browser_download_url':self.slim,'state':'uploaded',
             'size':313763526,'digest':'sha256:'+'a'*64}]}
        signature=base64.b64encode(b'a'*64).decode()
        self.feed=f'<rss xmlns:sparkle="{mod.NS[1:-1]}"><channel><item><sparkle:version>132</sparkle:version><sparkle:shortVersionString>3.6</sparkle:shortVersionString><enclosure url="{self.full}" length="2097787976" sparkle:edSignature="{signature}"/></item></channel></rss>'
    def test_exact_latest_and_matching_slim(self):
        self.assertEqual(mod.latest_archive(self.feed),self.latest)
        self.assertEqual(mod.matching_slim(self.latest,self.release),self.slim)
    def test_missing_or_invalid_companion_does_not_guess(self):
        for change in ('missing','duplicate','digest','size','url','draft','prerelease','tag','full-size'):
            with self.subTest(change=change):
                r=copy.deepcopy(self.release)
                if change=='missing':r['assets'].pop()
                elif change=='duplicate':r['assets'].append(copy.deepcopy(r['assets'][1]))
                elif change=='digest':r['assets'][1]['digest']='sha256:invalid'
                elif change=='size':r['assets'][1]['size']=0
                elif change=='url':r['assets'][1]['browser_download_url']='https://elsewhere.invalid/file'
                elif change=='draft':r['draft']=True
                elif change=='prerelease':r['prerelease']=True
                elif change=='tag':r['tag_name']='v3.5'
                elif change=='full-size':r['assets'][0]['size']=1
                self.assertIsNone(mod.matching_slim(self.latest,r))
    def test_feed_version_build_and_signature_must_match(self):
        for value in [self.feed.replace('v3.6/','v3.5/'),self.feed.replace('>132<','>131<'),
                      self.feed.replace('>3.6<','>3.5<'),self.feed.replace('2097787976','0'),
                      self.feed.replace('sparkle:edSignature=','sparkle:other=')]:
            with self.assertRaises(ValueError):mod.latest_archive(value)
if __name__=='__main__':unittest.main()
