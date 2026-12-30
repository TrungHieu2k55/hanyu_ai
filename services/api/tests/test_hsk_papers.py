import asyncio
import unittest
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient
from app.core.ports import Identity
from app.features.exams.hsk_papers import PARTS, MINIMUM
from app.main import create_app
from app.backend import PostgresBackend
from app.infrastructure.postgres import Database
from test_accounts_postgres import POLICIES
from test_ocr_postgres import DSN, TERMS, FixtureImages, TestTokens

def sample(level, quick):
    items = []
    layout = [[10],[10]] if quick else PARTS[level-1]
    wrote = 0
    for s, parts in enumerate(layout):
        for p, n in enumerate(parts, 1):
            for _ in range(n):
                items.append(dict(skill=s, part=p, passage="听" if not s else "",
                                  prompt=str(len(items)), options=["甲","乙"] if s<2 else [],
                                  key="甲",minimum=0 if s<2 else MINIMUM[level-1][wrote]))
                wrote += int(s==2)
    return dict(title="测试",level=level,quick=quick,items=items)



@unittest.skipUnless(DSN and '127.0.0.1' in DSN, "Requires isolated local PostgreSQL fixture")
class Papers(unittest.TestCase):
    def setUp(self):
        conn = psycopg.connect(DSN, autocommit=True, prepare_threshold=None)
        self.addCleanup(conn.close)
        users={r:Identity(uuid4(),uuid4()) for r in ("admin","learner","other")}
        self.client=TestClient(create_app(verifier=TestTokens(users),backend=PostgresBackend(
            Database(DSN,bytes(range(32)),TERMS),FixtureImages(),policies=POLICIES)),
            backend_options={"loop_factory":asyncio.SelectorEventLoop})
        self.addCleanup(self.client.close)
        for role,u in users.items():
            conn.execute("INSERT INTO auth.users VALUES (%s)",(u.user_id,))
            conn.execute("INSERT INTO auth.sessions(id,user_id) VALUES (%s,%s)",(u.session_id,u.user_id))
            self.call("me/bootstrap",dict(display_name=role,terms_version=TERMS,
                training_policy_version=POLICIES["training_policy_version"],training_opt_in=False),role,201)
        conn.execute("UPDATE app.profiles SET role='admin' WHERE id=%s",(users["admin"].user_id,))

    def call(self,path,body=None,role="admin",status=200,key=None):
        headers={"Authorization":"Bearer "+role}
        if body is not None:
            headers["Idempotency-Key"]=key or str(uuid4())
        res=self.client.request("GET" if body is None else "POST","/v1/"+path,headers=headers,json=body)
        self.assertEqual(res.status_code,status,res.text[:200])
        return res.json()

    def test_layouts(self):
        for l in range(1,7):
            for quick in [True,False]:
                body=sample(l,quick)
                created=self.call("admin/hsk-papers",body)
                saved=self.call("admin/hsk-papers/"+created["id"])
                self.assertEqual(saved["items"],body["items"])
                body["items"].pop()
                self.call("admin/hsk-papers",body,status=422)

    def test_lifecycle(self):
        body=sample(6,False)
        body["items"][0]["passage"]="题"*4000
        self.call("admin/hsk-papers",body,"learner",403)
        self.call("admin/hsk-papers",role="learner",status=403)
        key=str(uuid4())
        meta=self.call("admin/hsk-papers",body,key=key)
        self.assertEqual(meta,self.call("admin/hsk-papers",body,key=key))
        ref=dict(id=meta["id"])
        self.assertNotIn(meta["id"],[p["id"] for p in self.call("hsk-papers",role="learner")["papers"]])
        self.call("hsk-papers/start",ref,"learner",404)
        publish=dict(**ref,status="published",revision=1)
        self.call("admin/hsk-papers/status",publish)
        self.call("admin/hsk-papers/status",publish,status=409)
        self.assertIn(meta["id"],[p["id"] for p in self.call("hsk-papers",role="learner")["papers"]])
        start=self.call("hsk-papers/start",ref,"learner")
        self.assertFalse(any("key" in q for q in start["items"]))
        attempt=dict(level=6,quick=False,ticket=start["ticket"],submitKey=str(uuid4()),
                     paperTitle=meta["title"],start=10,seed=101,answers=[""]*82,index=7,stage=0,
                     early=0,end=None,marks={},feedback={},score=None,
                     snapshot=[dict(item,key="") for item in start["items"]])
        row=dict(attempt_id=start["ticket"],changed_ms=1234,state=attempt)
        self.call("hsk-progress",row,"learner")
        self.call("hsk-progress",row,"other",404)
        self.assertEqual(self.call("hsk-progress",role="learner")["attempts"][0],row)
        self.call("admin/hsk-papers/status",dict(**ref,status="withdrawn",revision=2))
        self.call("hsk-papers/start",ref,"learner",404)
        submit=dict(ticket=start["ticket"],answers=[""]*82)
        self.call("hsk-papers/submit",submit,"other",404)
        self.assertEqual(self.call("hsk-papers/submit",submit,"learner")["keys"],["甲"]*82)

    def test_invalid(self):
        for change in [dict(skill=2),dict(options=["甲","甲"]),dict(passage=""),dict(key="丙"),dict(part=2)]:
            body=sample(1,True)
            body["items"][0].update(change)
            self.call("admin/hsk-papers",body,status=422)

    def test_progress(self):
        state=dict(level=1,quick=True,seed=3,start=10,end=None,index=1,stage=0,early=0,
                   answers=['甲']+['']*19,marks={},feedback={})
        entry=dict(attempt_id='10-3',changed_ms=100,state=state)
        path="hsk-progress"
        self.call(path,entry,"learner")
        self.assertEqual(self.call(path,role="other")['attempts'],[])
        self.assertEqual(self.call(path,role="learner")['attempts'],[entry])
        self.call(path,dict(entry,changed_ms=101,state=dict(state,end=21)),"learner")
        self.call(path,dict(entry,changed_ms=102),"learner")
        self.assertEqual(self.call(path,role="learner")['attempts'][0]["state"]["end"],21)
        self.call(path,dict(entry,state=dict(state,answers=[])),"learner",422)
        self.call(path,dict(entry,changed_ms=100,state={"discarded":True}),"other")
        self.assertEqual(self.call(path,role="learner")['attempts'][0]["state"]["end"],21)
