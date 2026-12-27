#!/usr/bin/env python3
"""Run the actual native aggregate retry client against a disposable loopback DB."""
import pathlib,os,sys,tempfile,threading,subprocess
from server import CountStore,TelemetryServer
scratch=pathlib.Path(sys.argv[1]).resolve()
assert str(scratch).startswith('/Volumes/Games/BuildScratch/')
with tempfile.TemporaryDirectory(prefix='native-rescue-v3-',dir=scratch) as temp:
    server=TelemetryServer(('127.0.0.1',0),CountStore(pathlib.Path(temp)/'counts.sqlite3'),'f'*32)
    thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
    try:
        env=dict(os.environ,FORUM_RESCUE_V3_TEST_PORT=str(server.server_port))
        subprocess.run(sys.argv[2:],env=env,check=True)
    finally:
        server.shutdown();server.server_close();thread.join()
