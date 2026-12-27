#!/usr/bin/env python3
"""Stage and directly execute ONLY the isolated invisible AppKit probe.
No `open`, actual app, browser, player data, signed service or audio involved.
The caller must first finish the managed native link and confirm user test idle.
"""
import fcntl, os, pathlib, plistlib, shutil, subprocess, sys, uuid
root=pathlib.Path(sys.argv[1]).resolve();resources=pathlib.Path(sys.argv[2]).resolve()
assert str(root)=='/Volumes/Games/BuildScratch/LemmingsDailyChallenge-20261227'
assert shutil.disk_usage('/').free>=40*1024**3 and shutil.disk_usage('/Volumes/Games').free>=150*1024**3
assert subprocess.run(['pgrep','-x','XCOM 2 WotC'],stdout=subprocess.DEVNULL).returncode==1,'XCOM benchmark active'
products=root/'SwiftPM/out/Products/Debug'
assert (products/'LemmingsDailyUIProbe').is_file(),'Native probe link unavailable'
with open(root.parent/'.build.lock','rb') as lease:
    # Do not contend with real build or test work; release immediately after
    # our own short smoke execution, leaving the existing lease file intact.
    fcntl.flock(lease,fcntl.LOCK_EX|fcntl.LOCK_NB)
    token=uuid.uuid4().hex
    workspace=root/'DesktopUIEvidence'/token; workspace.mkdir(parents=True,mode=0o700)
    app=workspace/'LemmingsDailyUIProbe.app';contents=app/'Contents';bin_dir=contents/'MacOS';bundle_resources=contents/'Resources'
    for p in (bin_dir,bundle_resources):p.mkdir(parents=True,mode=0o700)
    executable=bin_dir/'LemmingsDailyUIProbe';shutil.copy2(products/'LemmingsDailyUIProbe',executable)
    shutil.copytree(products/'ForumChallengeProbe_NxlvKit.bundle',bundle_resources/'ForumChallengeProbe_NxlvKit.bundle')
    with open(contents/'Info.plist','wb') as f:
        plistlib.dump({'CFBundleIdentifier':'dev.veland.lemmings.integration-tests.forum-'+token,
          'CFBundleName':'Lemmings private UI QA','CFBundleExecutable':'LemmingsDailyUIProbe',
          'CFBundlePackageType':'APPL','CFBundleVersion':'1','CFBundleShortVersionString':'1.0',
          'LSBackgroundOnly':True,'LSUIElement':True},f)
    output=workspace/'captures';output.mkdir(mode=0o700)
    synthetic_home=workspace/'synthetic-home';synthetic_home.mkdir(mode=0o700)
    support=workspace/'synthetic-support';support.mkdir(mode=0o700)
    env=dict(os.environ,HOME=str(synthetic_home),CFFIXED_USER_HOME=str(synthetic_home),
             LEMMINGS_TEST_APPLICATION_SUPPORT=str(support),NSUnbufferedIO='YES')
    # No inherited candidate production endpoint or game source selection.
    for key in ('FORUM_RANKINGS_HTTPS_ORIGIN','FORUM_MIXED_CHALLENGES','LEMMINGS_PRIVATE_QUALIFICATION'):
        env.pop(key,None)
    try:
        with open(workspace/'probe.log','wb') as log:
            result=subprocess.run(['nice','-n15',str(executable),str(resources),str(root/'source/Documentation/ForumChallenges'),
                str(root/'source/Resources/Progression/forum-daily-v2.json'),str(output)],env=env,stdout=log,stderr=subprocess.STDOUT,timeout=60)
        print(f'{workspace}\nreturn code {result.returncode}')
        if result.returncode: raise SystemExit(result.returncode)
    finally:
        # Keep private capture/log evidence only; delete exact synthetic data
        # and executable copy that this run created, not source/build artefacts.
        for p in (synthetic_home,support,app):shutil.rmtree(p)
