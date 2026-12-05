import json
import unittest
from verify_pmx_marker import CASES,QUICK_CASES,classify,read_marker,verified_record,verify_suite_manifest

def sample(pid=100,**kw):
    v=dict(schema=1,pid=pid,thread=1000+pid,vertices=24576,mode="default",
           process_one=False,available=4,requested=3,observed=3)
    v.update(kw)
    return json.dumps(v).encode()+b"\n"

def suite(a=None,z=None,c=None):
    return [(sample(100,**(a or {})),100),
            (sample(101,mode="serial",available=0,requested=0,observed=0),101),
            (sample(102,mode="omp1",requested=1,observed=1),102),
            (sample(103,**(c or dict(process_one=True,available=1,requested=1,observed=1))),103),
            (sample(104,**(z or {})),104)]

class Markers(unittest.TestCase):
    def reject(self,text,pid=100):
        with self.assertRaises(ValueError):
            read_marker(text,pid,"default",False)
    def test_positive(self):
        self.assertEqual(classify(suite())["result"],"discriminating")
        self.assertEqual(read_marker(sample()[:-1]+b"\r\n",100,"default",False)["observed"],3)
    def test_missing_extra(self):
        self.reject(sample(extra=True)); self.reject(sample().replace(b'"schema": 1, ',b''))
    def test_duplicate(self):
        self.reject(sample().replace(b'"schema":',b'"schema": 1, "schema":',1))
    def test_line_integrity(self):
        for b in (b"",sample()+sample(),sample()[:-1],sample()+b"\n",b"[]\n",b" "*2000,sample()[:-1]+b"\r"):
            with self.subTest(b=b[:20]): self.reject(b)
    def test_type(self):
        for kwargs in (dict(observed=True),dict(process_one=0),dict(schema=1.0),dict(mode=[])):
            with self.subTest(kwargs=kwargs): self.reject(sample(**kwargs))
    def test_stale_and_wrong_fixture(self):
        self.reject(sample(),101); self.reject(sample(vertices=16384)); self.reject(sample(thread=0)); self.reject(sample(schema=2))
    def test_counter_bounds(self):
        self.reject(sample(observed=4)); self.reject(sample(available=2)); self.reject(sample(requested=0))
    def test_global_ineffective(self):
        with self.assertRaises(ValueError): classify(suite(c=dict(process_one=True,available=4,requested=3,observed=3)))
    def test_env_missing(self):
        with self.assertRaises(ValueError): classify(suite(c=dict(available=1,requested=1,observed=1)))
    def test_nondiscriminating(self):
        for s in (suite(a=dict(observed=1)),suite(z=dict(observed=2)),suite(z=dict(available=3))):
            r=classify(s)
            self.assertEqual(r["result"],"nondiscriminating")
            self.assertEqual(len(r["markers"]),5)
    def test_local_wrong_mode(self):
        for mode,kw in (("serial",dict(available=0,requested=0,observed=1)),("omp1",dict(requested=2,observed=2))):
            with self.assertRaises(ValueError): read_marker(sample(mode=mode,**kw),100,mode,False)
    def test_duplicate_pid(self):
        s=suite(); s[4]=(sample(100),100)
        with self.assertRaises(ValueError): classify(s)
class Manifest(unittest.TestCase):
    @staticmethod
    def manifest():
        rows=[]
        for i,((raw,pid),(mode,one)) in enumerate(zip(suite(),CASES),1):
            e=verified_record(raw,pid,mode,one)
            rows.append(dict(case=i,pid=pid,thread=1000+pid,birth=100000+pid,
                        sha256=e["sha256"],raw_b64=e["raw_b64"]))
        return rows
    def test_quick_aba(self):
        source=self.manifest()
        rows=[source[i] for i in (0,1,4)]
        rows[2]["case"]=3
        self.assertEqual(verify_suite_manifest(json.dumps(rows).encode(),QUICK_CASES)["result"],"discriminating")
        with self.assertRaises(ValueError):
            verify_suite_manifest(json.dumps(rows[1:]+rows[:1]).encode(),QUICK_CASES)
    def test_manifest_success_and_negative(self):
        m=self.manifest()
        self.assertEqual(verify_suite_manifest(json.dumps(m).encode())["result"],"discriminating")
        for key,value in (("sha256","wrong"),("thread",99),("case",3),("raw_b64","?"),("birth",False)):
            m=self.manifest()
            m[0][key]=value
            with self.subTest(key=key),self.assertRaises(ValueError):
                verify_suite_manifest(json.dumps(m).encode())
if __name__=="__main__":
    unittest.main()
