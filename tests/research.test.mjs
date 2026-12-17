import test from 'node:test'
import assert from 'node:assert/strict'
import {readingList,grounded} from '../research.mjs'
import {fromBrowser} from '../search.mjs'

test('Google redirects keep separate candidates',()=>{
 const hits=Array.from({length:6},(_,i)=>({url:'https://www.google.com/url?q=encoded'+i,title:'SampleTech '+i,summary:'SampleTech'}))
 assert.equal(fromBrowser('SampleTech',hits).length,5)
 assert.equal(fromBrowser('SampleTech',hits,10).length,6)
})
test('planner selects an index, retries failures and skips duplicates',async()=>{
 const calls=[]
 const list=readingList([1,2,3,4,5,6],async i=>{
   calls.push(i)
   return i===1?null:{url:'https://example.org/'+(i===2?0:i),body:'text'+i}
 },new AbortController().signal)
 await list.tool.execute('id',{number:3})
 await list.tool.execute('id',{number:30})
 const pages=await list.finish()
 assert.deepEqual(calls,[2,0,1,3,4])
 assert.equal(pages.length,3)
})
test('cancelled operations do not start a read',async()=>{
 const list=readingList([1],()=>assert.fail(),AbortSignal.abort())
 await assert.rejects(list.finish(),{name:'AbortError'})
})
test('unsupported numbers and nonexistent citations are filtered',()=>{
 const pages=[{body:'SampleTechは画像編集ソフトを提供しています。'}]
 const answer=grounded('SampleTechは画像編集ソフトを提供しています[9]。2029年には画像編集ソフトを提供しています[1]。',pages,'SampleTech')
 assert.match(answer,/\[1\]/)
 assert.doesNotMatch(answer,/\[9\]|2029/)
})
