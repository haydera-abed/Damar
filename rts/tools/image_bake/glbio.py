import json,struct,numpy as np
def load(path):
    d=open(path,'rb').read()
    n=struct.unpack_from('<I',d,12)[0]; j=json.loads(d[20:20+n]); b=d[20+n+8:]
    def acc(i):
        a=j['accessors'][i]; v=j['bufferViews'][a['bufferView']]; o=v.get('byteOffset',0)+a.get('byteOffset',0)
        k={'SCALAR':1,'VEC2':2,'VEC3':3}[a['type']]; t={5126:np.float32,5125:np.uint32,5123:np.uint16}[a['componentType']]
        r=np.frombuffer(b,dtype=t,count=a['count']*k,offset=o); return r.reshape(-1,k) if k>1 else r
    p=j['meshes'][0]['primitives'][0]
    return (acc(p['attributes']['POSITION']).astype(np.float64), acc(p['attributes']['NORMAL']).astype(np.float64),
            acc(p['attributes']['TEXCOORD_0']).astype(np.float64), acc(p['indices']).astype(np.int64).reshape(-1,3))
