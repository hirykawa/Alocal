import test from 'node:test'
import assert from 'node:assert/strict'
import {remember,conversation,instructions,stepsFor} from '../conversation.mjs'
const model={api:'openai-completions',provider:'local',id:'local-model'}
const reply={content:[{type:'thinking',thinking:'hidden'},{type:'toolCall',arguments:{secret:123}},{type:'text',text:'answer'}],usage:{totalTokens:12},stopReason:'stop'}
test('keep original instructions and visible answers across modes',()=>{
 const first=remember([],'継続する指示',reply)
 const next=remember(first,'確認して',reply)
 const messages=conversation(next,model)
 assert.deepEqual(messages.map(m=>m.content[0].text),['継続する指示','answer','確認して','answer'])
 assert.equal(messages[1].usage.totalTokens,12)
 assert.doesNotMatch(JSON.stringify(messages),/hidden|secret|toolCall/)
 assert.equal(first.length,1)
 assert.deepEqual(conversation([],model),[])
 assert.deepEqual(remember(next,'error',{stopReason:'error'}),next)
 const resumed=remember(next,'続けて',reply,true)
 assert.equal(resumed.length,2)
 assert.equal(resumed[1].answer,'answeranswer')
})
test('bounded memory keeps first and latest requests',()=>{
 let turns=[]
 for(let i=0;i<60;i++)turns=remember(turns,String(i),{...reply,content:'A'.repeat(12000)})
 assert.equal(turns.length,32)
 const context=conversation(turns,model)
 assert.equal(context[0].content[0].text,'0')
 assert.equal(context.at(-2).content[0].text,'59')
 assert.ok(context.reduce((n,m)=>n+m.content[0].text.length,0)<=26000)
})
test('profile applies while steps are restricted to new agent chat turns',()=>{
 const profile={prompt:'いつも日本語で',enabled:true,steps:'one\n\ntwo\nthree\nfour\nfive\nsix'}
 assert.match(instructions(profile),/いつも日本語で/)
 assert.deepEqual(stepsFor(profile,'',false),['one','two','three','four','five'])
 for(const mode of ['web','research','navigate','artifact','page'])assert.deepEqual(stepsFor(profile,mode,false),[])
 assert.deepEqual(stepsFor(profile,'',true),[])
 assert.deepEqual(stepsFor({...profile,enabled:false},'',false),[])
})
