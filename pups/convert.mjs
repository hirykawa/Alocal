import fs from 'node:fs'
import path from 'node:path'
import {Worker,isMainThread,workerData,parentPort} from 'node:worker_threads'
import {gunzipSync} from 'node:zlib'

const resource=name=>fs.readFileSync(new URL(name,import.meta.url))
const layout=JSON.parse(gunzipSync(resource('layout.json.gz')))
export const total=Math.max(...layout.map(([, ,p,n])=>p+n))
function read(fd,at,len){
 const buf=Buffer.allocUnsafeSlow(len)
 for(let i=0;i<len;){
   const n=fs.readSync(fd,buf,i,len-i,at+i)
   if(!n)throw Error('Incomplete model shard')
   i+=n
 }
 return buf
}
function write(fd,buf,pos){
 for(let i=0;i<buf.length;){
   const n=fs.writeSync(fd,buf,i,buf.length-i,pos+i)
   if(!n)throw Error('Incomplete write')
   i+=n
 }
}
function shard(file){
 const fd=fs.openSync(file,'r')
 const len=Number(read(fd,0,8).readBigUInt64LE())
 const header=JSON.parse(read(fd,8,len))
 return key=>{
   if(!header[key])return
   const [a,b]=header[key].data_offsets
   return read(fd,8+len+a,b-a)
 }
}
function run({root,out,index,count}){
 const fd=fs.openSync(out,'r+')
 const meta=JSON.parse(fs.readFileSync(path.join(root,'pack.json')))
 const files=meta.files.map(n=>shard(path.join(root,n)))
 const {memory,lookup,expert}=new WebAssembly.Instance(new WebAssembly.Module(resource('quant.wasm'))).exports
 const offset=memory.buffer.byteLength
 memory.grow(2304)
 const mem=Buffer.from(memory.buffer)
 function load(buf,at){buf.copy(mem,at);return at+Math.ceil(buf.length/16)*16}
 const table=layout.find(([n])=>n==='per_layer_token_embd.weight')
 const [rows]=meta.lookup_shape
 for(let i=index;i<128;i+=count){
   const raw=fs.readFileSync(path.join(root,'lookup',String(i).padStart(3,'0')+'.tern'))
   const dest=load(raw,offset)
   lookup(offset,dest,rows)
   const len=rows*72
   write(fd,mem.subarray(dest,dest+len),table[2]+i*len)
   parentPort.postMessage(len)
 }
 const jobs=layout.filter(([n])=>/ffn_(down|gate)_exps/.test(n))
 for(let i=index;i<jobs.length*4;i+=count){
   const [name,key,pos,len]=jobs[Math.floor(i/4)]
   const part=i%4, width=meta.expert_shapes[key][2]
   const trits=files[5+part],steps=files[1+part]
   const a=load(trits(key+'.trits'),offset)
   const b=load(steps(key+'.ratio'),a)
   const c=load(trits(key+'.scale'),b)
   const d=load(Buffer.from(new Float32Array(meta.signs[width]).buffer),c)
   const dst=load(Buffer.from(new Float32Array(meta.levels).buffer),d)
   expert(offset,a,b,c,d,dst,width,width===512?67108864:134217728)
   const size=len/4
   write(fd,mem.subarray(dst,dst+size),pos+part*size)
   if(width===2048){
     const up=layout.find(([n])=>n===name.replace('gate_exps','up_exps'))
     write(fd,mem.subarray(dst+size,dst+2*size),up[2]+part*size)
   }
   parentPort.postMessage(width===512?size:2*size)
 }
 fs.closeSync(fd)
}
if(!isMainThread)run(workerData)
export async function convert(root,out,progress){
 const header=gunzipSync(resource('header.bin.gz'))
 fs.writeFileSync(out,header)
 fs.truncateSync(out,total)
 const count=4
 let bytes=header.length
 const advance=n=>progress((bytes+=n)/total)
 const workers=Array.from({length:count},(_,index)=>new Worker(new URL(import.meta.url),{workerData:{root,out,index,count}}))
 try{
   await Promise.all(workers.map(w=>new Promise((ok,fail)=>{
     w.on('message',advance).on('error',fail).on('exit',code=>code?fail(Error('Conversion failed')):ok())
   })))
   await shared(root,out,advance)
 }finally{for(const w of workers)await w.terminate()}
}

// Linear-attention V heads use tiled broadcast order in ggml, grouped order in the source.
function transposeHeads(data,start,stride){
 const part=data.subarray(start)
 if(part.length%(32*stride))throw Error('Unexpected head shape')
 const tmp=Buffer.alloc(32*stride)
 for(let i=0;i<part.length;i+=tmp.length){
   for(let h=0;h<32;h++)part.copy(tmp,(h%2*16+(h>>1))*stride,i+h*stride,i+(h+1)*stride)
   tmp.copy(part,i)
 }
}
function reorder(data,key,bytes,block){
 const move=(offset,width)=>transposeHeads(data,offset*bytes/block,width*bytes/block)
 if(!key.includes('.linear_attn.'))return
 if(key.endsWith('in_proj_qkv.weight'))move(4096*2048,128*2048)
 if(key.endsWith('in_proj_z.weight'))move(0,128*2048)
 if(key.endsWith('out_proj.weight'))move(0,128)
 if(/in_proj_[ab]\.weight$/.test(key))move(0,2048)
 if(/A_log$|dt_bias$/.test(key))move(0,1)
 if(key.endsWith('conv1d.weight'))move(4096*4,128*4)
}
export async function shared(root,out,advance){
 const files=['small','shared','embeddings'].map(n=>shard(path.join(root,n+'.safetensors')))
 const fd=fs.openSync(out,'r+')
 for(const [name,key,pos,len,type] of layout){
   if(type==='Q4_0')continue
   const raw=files[0](key)
   let result
   if(raw){
     const words=new Uint16Array(raw.buffer)
     const floats=new Float32Array(words.length),bits=new Uint32Array(floats.buffer)
     for(let i=0;i<words.length;i++)bits[i]=words[i]<<16
     if(key.endsWith('A_log'))for(let i=0;i<words.length;i++)floats[i]=-Math.exp(floats[i])
     if((key.endsWith('norm.weight')&&!key.endsWith('linear_attn.norm.weight'))||key.includes('.ple.norm_'))
       for(let i=0;i<words.length;i++)floats[i]+=1
     if(type==='Q8_0'){
       result=Buffer.alloc(len)
       const half=new Float16Array(result.buffer)
       for(let i=0,j=0;i<floats.length;i+=32,j+=34){
         let max=0
         for(let k=i;k<i+32;k++)max=Math.max(max,Math.abs(floats[k]))
         half[j/2]=max/127
         for(let k=0;k<32;k++)result[j+k+2]=Math.round(floats[i+k]*127/max)
       }
       reorder(result,key,34,32)
     }else{
       result=Buffer.from(type==='F16'?new Float16Array(floats).buffer:floats.buffer)
       reorder(result,key,type==='F16'?2:4,1)
     }
   }else{
     const get=files[1](key+'.s')?files[1]:files[2]
     const src=get(key+'.q'),scales=get(key+'.s')
     if(src.length!==scales.length*64||type!=='Q8_0')throw Error(key)
     const offset=name.endsWith('indexer.k_proj.weight')?1048576:0
     result=Buffer.allocUnsafeSlow(len)
     for(let i=offset,j=0;j<len;i+=32,j+=34){
       result[j]=scales[(i>>7)*2];result[j+1]=scales[(i>>7)*2+1]
       for(let k=0;k<32;k++)result[j+2+k]=src[i+k]-127
     }
     reorder(result,key,34,32)
   }
   if(result.length!==len)throw Error('Wrong tensor size '+key)
   write(fd,result,pos)
   advance(len)
   await new Promise(resolve=>setImmediate(resolve))
 }
 fs.closeSync(fd)
}
