import {test} from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import {gunzipSync} from 'node:zlib'
import {total} from '../pups/convert.mjs'
const read=name=>fs.readFileSync(new URL('../pups/'+name,import.meta.url))
const wasm=new WebAssembly.Module(read('quant.wasm'))

test('model layout covers the header, 40 MoE layers and complete lookup table',()=>{
 const header=gunzipSync(read('header.bin.gz'))
 assert.equal(header.toString('ascii',0,4),'GGUF')
 const tensors=JSON.parse(gunzipSync(read('layout.json.gz')))
 assert.equal(Number(header.readBigUInt64LE(8)),tensors.length)
 assert.equal(tensors.filter(([k])=>k.includes('_exps.weight')).length,120)
 assert.equal(tensors.find(([k])=>k==='per_layer_token_embd.weight')[3],128*1250028*72)
 let pos=header.length
 for(const [,key,start,len] of tensors){
   assert.equal(start,pos,key)
   pos+=Math.ceil(len/32)*32
 }
 assert.equal(total,pos)
 const files=read('sha256.txt').toString().trim().split(/\r?\n/)
 assert.equal(files.length,140)
 for(const f of files)assert.match(f,/^[a-f0-9]{64}  (lookup\/\d{3}\.tern|[a-z0-9.-]+)$/)
})
test('decode all lookup trits and preserve row scales across byte boundaries',()=>{
 const {memory,lookup}=new WebAssembly.Instance(wasm).exports
 const src=memory.buffer.byteLength
 memory.grow(1)
 const buf=new Uint8Array(memory.buffer,src)
 for(let i=0;i<52;i++)buf[i]=i*7%243
 buf.set([13,4,42,1],52)
 lookup(src,src+100,2)
 for(let i=0;i<256;i++){
   const at=100+Math.floor(i/32)*18
   assert.equal(buf[at],i<128?13:42)
   const q=(buf[at+2+i%16]>>(i%32<16?0:4))&15
   assert.equal(q-8,Math.floor(buf[Math.floor(i/5)]/3**(i%5))%3-1)
 }
})
test('single nonzero expert coefficient spreads over the rotated block',()=>{
 const {memory,expert}=new WebAssembly.Instance(wasm).exports
 const src=memory.buffer.byteLength
 memory.grow(1)
 const buf=new Uint8Array(memory.buffer,src)
 buf.fill(121,0,103);buf[0]=122
 new Uint16Array(memory.buffer,src+160,2).fill(0x3c00)
 new Float32Array(memory.buffer,src+200,512).fill(1)
 expert(src,src+120,src+160,src+200,src+2300,src+2400,512,512)
 for(let i=2400;i<2400+16*18;i+=18){
   const d=new Float16Array(memory.buffer,src+i,1)[0]
   assert.ok(Math.abs(-8*d-1/Math.sqrt(512))<0.00005)
   assert.ok(buf.slice(i+2,i+18).every(x=>x===0))
 }
})
