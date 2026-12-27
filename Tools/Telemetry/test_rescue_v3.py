import unittest,tempfile,pathlib,sqlite3,http.client,json,threading,uuid,concurrent.futures
from unittest.mock import patch
from server import CountStore,TelemetryServer,validate_rescue,RESCUE_COUNTRY_CODES
class Rescue(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.path=pathlib.Path(self.temp.name)/'count.db'
  self.store=CountStore(self.path);self.start()
 def start(self):
  self.server=TelemetryServer(("127.0.0.1",0),self.store,"a"*32)
  self.thread=threading.Thread(target=self.server.serve_forever,daemon=True);self.thread.start()
 def stop(self):
  self.server.shutdown();self.server.server_close();self.thread.join()
 def tearDown(self):
  self.stop();self.temp.cleanup()
 def req(self,method,path,value=None,expected=200,raw=None):
  conn=http.client.HTTPConnection("127.0.0.1",self.server.server_port,timeout=10)
  try:
   conn.request(method,path,raw if raw is not None else (json.dumps(value) if value is not None else None),{"Content-Type":"application/json"} if value is not None or raw is not None else {})
   r=conn.getresponse();b=r.read();self.assertEqual(r.status,expected);self.assertEqual(r.getheader("Cache-Control"),"no-store")
   return json.loads(b) if b else None
  finally:conn.close()
 def post(self,event,expected=200):
  return self.req("POST","/v3/rescue-events",event,expected)
 def event(self,country="AU",amount=123):
  return {"event":"lemmings_saved","country":country,"amount":amount,"nonce":str(uuid.uuid4())}
 def test_http_existing_totals_and_replay_restart(self):
  self.req("POST","/v1/event",{"v":2,"event":"lemmings_saved","amount":150,"country":"IL"},204)
  self.req("POST","/v1/event",{"v":2,"event":"lemmings_saved","amount":200,"country":"NO"},204)
  self.assertEqual(self.req("GET","/v3/capabilities"),{"rescueEvents":1})
  first=self.event();self.assertEqual(self.post(first),{"outcome":"accepted"})
  self.assertEqual(self.post(first),{"outcome":"unchanged"})
  self.assertEqual(self.post(dict(first,amount=124),409),{"error":"nonce_conflict"})
  self.assertEqual(self.post(dict(first,country=None),409),{"error":"nonce_conflict"})
  self.stop();self.store=CountStore(self.path);self.start()
  self.assertEqual(self.post(first),{"outcome":"unchanged"})
  second=self.event(None,25);self.assertEqual(self.post(second),{"outcome":"accepted"})
  second.pop("country");self.assertEqual(self.post(second),{"outcome":"unchanged"})
  board=self.req("GET","/v1/saved-by-country")
  self.assertEqual(board,{"saved":498,"unattributed":25,"smallCountryRescues":150,"minimumCountryRescues":100,"countries":[{"country":"NO","saved":200},{"country":"AU","saved":123}]})
  with sqlite3.connect(self.path) as conn:
   self.assertEqual(conn.execute("SELECT count(*) FROM rescue_nonce_receipts").fetchone()[0],2)
   self.assertEqual([r[1] for r in conn.execute("PRAGMA table_info(rescue_nonce_receipts)")],["nonce_hash","payload_hash"])
  self.assertNotIn(first["nonce"].encode(),self.path.read_bytes())
  self.assertNotIn(second["nonce"].encode(),self.path.read_bytes())
 def test_concurrent_duplicate_atomic(self):
  event=self.event()
  with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
   outcomes=list(pool.map(lambda _:self.post(event)["outcome"],range(10)))
  self.assertEqual(outcomes.count("accepted"),1)
  self.assertEqual(outcomes.count("unchanged"),9)
  self.assertEqual(self.store.saved_total(),123)
 def test_conflict_invalid_no_write(self):
  self.assertEqual(len(RESCUE_COUNTRY_CODES),248)
  e=self.event()
  for patchfields in ({"nonce":e["nonce"].upper()},{"nonce":"x"},{"country":"IL"},{"country":"ZZ"},{"country":"au"},{"amount":0},{"amount":True},{"amount":1_000_001},{"userID":"X"},{"ip":"x"},{"game":"x"},{"event":"active_day"}):
   self.post(dict(e,**patchfields),400)
  self.req("POST","/v3/rescue-events",expected=400,raw=json.dumps(e)[:-1]+',"amount":1}')
  self.assertEqual(self.store.saved_total(),0)
 def test_storage_rollback_capacity_preserves_duplicates_and_legacy(self):
  event=self.event()
  with patch.object(CountStore,"_add_in_transaction",side_effect=sqlite3.OperationalError("synthetic fault")):
   self.post(event,503)
  self.assertEqual(self.store.saved_total(),0)
  self.assertEqual(self.post(event),{"outcome":"accepted"})
  with patch("server.RESCUE_MAX_DATABASE_BYTES",0):
   self.assertEqual(self.post(event),{"outcome":"unchanged"})
   self.post(self.event(),503)
   self.req("POST","/v1/event",{"v":2,"event":"lemmings_saved","amount":10,"country":"NO"},204)
  self.assertEqual(self.store.saved_total(),133)
if __name__=='__main__':unittest.main()
