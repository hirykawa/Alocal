import {test} from 'node:test'
import assert from 'node:assert/strict'
import {mkdtempSync,rmSync} from 'node:fs'
import {tmpdir} from 'node:os'
import path from 'node:path'
import {agents} from '../windows/library.mjs'

test('Windows agent definitions are independent and persist across reads',()=>{
 const dir=mkdtempSync(path.join(tmpdir(),'alocal-library-'))
 try{
  const run=data=>agents(dir,data)
  const entry={action:'saveAgent',name:'校正',prompt:'修正文だけを返す',enabled:true,steps:'確認\n報告',secret:'ignored'}
  const [first]=run(entry)
  assert.equal(first.secret,undefined)
  assert.throws(()=>run(entry))
  assert.throws(()=>run({...entry,name:'  '}))
  assert.throws(()=>run({...entry,name:'別',steps:'1\n2\n3\n4\n5\n6'}))
  const [,second]=run({...entry,name:'複製'})
  assert.notEqual(first.id,second.id)
  run({...entry,id:second.id,name:'別',prompt:'議事録を作る'})
  const rows=run({action:'listAgents'})
  assert.deepEqual(rows[0],first)
  assert.equal(rows[1].prompt,'議事録を作る')
  assert.deepEqual(run({action:'deleteAgent',id:second.id}),[first])
 }finally{rmSync(dir,{recursive:true,force:true})}
})
