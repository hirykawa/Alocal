export const contextSize=65536
export const defaultLimit=8192
export const maximumLimit=16384
export function generationLimit(value){
  return [4096,defaultLimit,maximumLimit].includes(value)?value:defaultLimit
}
export function continuationPrompt(partial){
  return partial
    ? '直前の回答が途中で切れました。前置きや既出の内容を繰り返さず、切れた箇所の続きだけを書いてください。ツールは再実行しないでください。'
    : '直前の質問に、取得済みの情報だけを使って簡潔に回答してください。ツールは再実行しないでください。'
}
// Only pass lifecycle metadata to the UI. Never forward thinking content or partial tool arguments.
export function describe(name){
  return ({current_datetime:'日時を取得中',terminal:'ターミナルを実行中',read:'ファイルを読み込み中',ls:'フォルダを確認中',write:'ファイルを書き込み中',edit:'ファイルを編集中'})[name] || name+' を実行中'
}
export function stageFor(event){
  if(event.type==='turn_start')return '入力を処理中'
  if(event.type==='tool_execution_start')return 'ツールを確認中 · '+event.toolName
  if(event.type==='tool_execution_end')return '実行結果を処理中'
  if(event.type!=='message_update')return
  const t=event.assistantMessageEvent.type
  if(t==='thinking_start'||t==='thinking_delta')return '推論中'
  if(t==='toolcall_start'||t==='toolcall_delta')return 'ツールの引数を準備中'
  if(t==='text_start'||t==='text_delta')return '回答を作成中'
}

// Prefer llama.cpp's assistant prefill so a split sentence or code block can continue in place.
export function continuePayload(p){
  delete p.tools
  delete p.tool_choice
  p.chat_template_kwargs={enable_thinking:false}
  const previous=p.messages.at(-2)
  if(previous?.role!=='assistant'||previous.tool_calls?.length||
     typeof previous.content!=='string'||!previous.content.trim())return
  p.messages.pop()
  p.continue_final_message='content'
  p.add_generation_prompt=false
}

// A tool's arguments, output and paths belong to the agent, not the transcript.
export function activityLabel(name, failed=false, cancelled=false) {
  const labels=new Map([['current_datetime','日時の確認'],['terminal','コマンドの実行'],
    ['read','ファイルの読み取り'],['ls','フォルダの確認'],['write','ファイルの書き込み'],['edit','ファイルの編集']])
  const label=labels.get(name) || (/^[A-Za-z][A-Za-z0-9_]{0,47}$/.test(name) ? name : '外部ツール')
  return label+(cancelled?'（キャンセル）':failed?'（失敗）':'')
}
