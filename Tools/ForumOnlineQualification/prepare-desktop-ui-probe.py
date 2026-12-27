#!/usr/bin/env python3
"""Stage the native invisible-window QA executable in an existing private probe.
No compiling/launching here. The caller separately gates disk and load.
Inputs are the isolated repo and its managed SwiftPM probe; not the live project.
"""
from pathlib import Path
import sys
source, probe = (Path(x).resolve() for x in sys.argv[1:3])
assert source.parent == probe.parent and source.parent.name == 'LemmingsDailyChallenge-20261227'
assert str(source).startswith('/Volumes/Games/BuildScratch/')
modules=probe/'Sources'
for name in ('LemmingsAudio','LemmingsGameArt','LemmingsTVCore'):
    destination=modules/name
    actual=source/'Sources'/name
    if not destination.exists(): destination.symlink_to(actual, target_is_directory=True)
    assert destination.resolve()==actual.resolve()
ui=modules/'LemmingsDailyUIProbe';ui.mkdir(exist_ok=True)
files=list((source/'Sources/LemmingsLocal').rglob('*.swift'))+[source/'Tools/ForumOnlineQualification/desktop-ui-probe.swift']
# Swift's parser rejects top-level expressions in main.swift under
# -parse-as-library even when that conditional block is inactive. Copy only
# the exact AppDelegate main source, removing the verified normal-launch tail
# so the QA @main is the sole possible process entry point. No application
# declarations or UI implementation are changed.
main=source/'Sources/LemmingsLocal/main.swift'
old=ui/'main.swift'
if old.is_symlink():
    assert old.resolve()==main.resolve()
    old.unlink()
assert not old.exists()
normal_launch='''#if !APP_INTEGRATION_TESTS
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
#endif
#endif
'''
text=main.read_text()
assert text.endswith(normal_launch),'Normal process launch tail changed; inspect before QA'
(ui/'AppDelegateProbe.swift').write_text(text[:-len(normal_launch)]+'#endif\n')
files.remove(main)
assert len({f.name for f in files})==len(files),'Duplicate source basename in native probe'
for f in files:
    link=ui/f.name
    if not link.exists(): link.symlink_to(f)
    assert link.resolve()==f.resolve()
package=probe/'Package.swift'
s=package.read_text()
if '.executableTarget(name:"LemmingsDailyUIProbe"' not in s:
    marker='.target(name:"LemmingsMobileCore",dependencies:["NxlvKit","LemmingsAppCore"]),'
    assert s.count(marker)==1
    s=s.replace(marker,marker+'''
.target(name:"LemmingsAudio",dependencies:["NxlvKit","LemmingsAppCore"]),
.target(name:"LemmingsTVCore",dependencies:["NxlvKit","LemmingsAppCore","LemmingsMobileCore"]),
.target(name:"LemmingsGameArt",dependencies:["NxlvKit","LemmingsAppCore","LemmingsMobileCore","LemmingsTVCore"]),
.executableTarget(name:"LemmingsDailyUIProbe",dependencies:["NxlvKit","LemmingsAppCore","LemmingsMobileCore","LemmingsAudio","LemmingsGameArt"],swiftSettings:[.define("ULTIMATE_LEMMIX_STORE"),.unsafeFlags(["-parse-as-library"])]),
''')
    package.write_text(s)
else:
    # This existing app flag enables unrelated visual-integration helpers not
    # linked by our private probe. The normal-launch tail is physically absent,
    # so compile the actual production UI without that flag.
    revised=s.replace('.define("APP_INTEGRATION_TESTS"),.define("ULTIMATE_LEMMIX_STORE")','.define("ULTIMATE_LEMMIX_STORE")')
    if revised!=s: package.write_text(revised)
print(f'Staged {len(files)} real source links + exact AppDelegate copy without process launch; no build')
