import test from 'node:test'
import assert from 'node:assert/strict'
import {generationLimit,contextSize,maximumLimit,stageFor,continuePayload,describe} from '../generation.mjs'
test('older preferences get 8192 tokens and unsupported settings fall back',()=>{
  assert.equal(generationLimit(),8192)
  for(const n of [4096,8192,16384])assert.equal(generationLimit(n),n)
  assert.equal(generationLimit(0),8192)
  assert.ok(contextSize>2*maximumLimit)
})
test('generation events label work without exposing thinking text or unfinished arguments',()=>{
  for(const [type,label] of [['thinking_delta','推論中'],['text_delta','回答を作成中'],['toolcall_delta','ツールの引数を準備中']]){
    assert.equal(stageFor({type:'message_update',assistantMessageEvent:{type,delta:'not displayed'}}),label)
  }
  assert.match(describe('terminal'),/ターミナル/)
  assert.match(describe('weather'),/weather/)
})
test('prefill continues partial content and disables further tool calls',()=>{
  const p={messages:[{role:'user',content:'hello'},{role:'assistant',content:'途中'},{role:'user',content:'continue'}],tools:[{}],tool_choice:'auto'}
  continuePayload(p)
  assert.equal(p.messages.at(-1).content,'途中')
  assert.equal(p.continue_final_message,'content')
  assert.equal(p.add_generation_prompt,false)
  assert.equal(p.tools,undefined)
  assert.equal(p.tool_choice,undefined)
  assert.equal(p.chat_template_kwargs.enable_thinking,false)
})
test('if no answer text exists request a fresh answer with thinking off',()=>{
  const p={messages:[{role:'assistant',content:''},{role:'user',content:'answer'}],tools:[{}]}
  continuePayload(p)
  assert.equal(p.messages.at(-1).content,'answer')
  assert.equal(p.continue_final_message,undefined)
  assert.equal(p.tools,undefined)
  assert.equal(p.chat_template_kwargs.enable_thinking,false)
})

import {activityLabel} from '../generation.mjs'
test('tool events reveal the operation only, without raw payloads or model-supplied paths',()=>{
  const result={content:[{type:'text',text:'should-not-appear'}]}
  assert.equal(stageFor({type:'tool_execution_end',result}),'実行結果を処理中')
  assert.equal(activityLabel('terminal'),'コマンドの実行')
  assert.equal(activityLabel('read',true),'ファイルの読み取り（失敗）')
  assert.equal(activityLabel('current_datetime'),'日時の確認')
  assert.equal(activityLabel('tool/path'),'外部ツール')
})
