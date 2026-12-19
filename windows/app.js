'use strict'
const $=selector=>document.querySelector(selector)
const token=location.hash.slice(1),input=$('#input'),submit=$('#submit'),chat=$('section')
const threads=[]
let current,reply,ready=false,busy=false,activeModel='LFM3-1.7B'
const model=$('#model')
model.onchange=async()=>{
 const selected=model.value
 model.value=activeModel
 if(busy||!ready||selected===activeModel)return
 model.disabled=true
 try{
   const {installed}=await post({action:'modelInfo'})
   if(selected==='Pack-of-Pups' && !installed && !confirm('Loyal Pack of Pups をダウンロードしますか？\nHugging Faceから約16 GBを取得し、GGUFに変換します。初回は空き容量51 GB、変換後は約32.7 GBを使います。LFM3より低速です。Apache License 2.0 が適用されます。'))return
   if(busy||!ready)return
   ready=false;refresh();status('モデルを準備中')
   await post({action:'model',model:selected})
 }catch{ready=true;status('切り替えに失敗しました')}
 finally{refresh()}
}
$('#cancelModel').onclick=()=>post({action:'stop'})
function status(text){$('#status').textContent=text}
function refresh(){
 model.disabled=busy||!ready
 submit.disabled=!ready
 submit.textContent=busy?'停止':'送信 ↵'
 const empty=!current.view.childElementCount
 $('main').classList.toggle('empty',empty)
 $('#welcome').hidden=!empty
 $('#welcome').textContent='✦  '+(current.name||'何をお手伝いしましょうか？')
 $('#tools').hidden=$('#hint').hidden=!!current.transform
 $('#privacy').textContent=current.transform==='mask'?'共有前にマスク漏れを確認してください。':current.transform==='slack'?'投稿文のみ作成します。Slackには送信しません。':current.transform?'ローカル変換':''
 input.placeholder=current.transform?'変換する文章を貼り付けてください':'メッセージを入力'
 for(const el of document.querySelectorAll('nav button,#shortcuts button,#manage,#profile,#fresh,#terminal,#web'))el.disabled=busy
 $('#profile').textContent=current.name || (current.enabled?'エージェント ON':current.prompt?'指示を設定済み':'会話の指示')
}
function select(thread){
 if(busy)return
 if(current)Object.assign(current,{draft:input.value,web:$('#web').checked,terminal:$('#terminal').checked})
 current=thread
 input.value=thread.draft
 $('#web').checked=thread.web
 $('#terminal').checked=thread.terminal
 chat.replaceChildren(thread.view)
 for(const t of threads)t.button.classList.toggle('active',t===thread)
 chat.scrollTop=chat.scrollHeight
 input.focus()
 refresh()
}
function fresh(agent){
 const thread={id:crypto.randomUUID(),button:document.createElement('button'),view:document.createElement('article'),prompt:'',steps:'',enabled:false,web:false,terminal:false,draft:''}
 if(agent)Object.assign(thread,{name:agent.name,transform:agent.transform,prompt:agent.prompt,enabled:agent.enabled,steps:agent.steps})
 thread.button.textContent=thread.name||'新しい会話'
 thread.button.onclick=()=>select(thread)
 threads.push(thread)
 $('nav').prepend(thread.button)
 select(thread)
}
function add(text,style=''){
 const p=document.createElement('p')
 p.className=style
 p.textContent=text
 current.view.append(p)
 refresh()
 chat.scrollTop=chat.scrollHeight
 return p
}
async function post(body){
 const r=await fetch('/action',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(body)})
 if(!r.ok)throw Error('送信できませんでした。')
 if(r.headers.get('Content-Type')==='application/json')return r.json()
}
async function ask(){
 if(!ready)return
 if(busy){await post({action:'stop'});return}
 const text=input.value.trim()
 if(!text)return
 if(!current.view.childElementCount && current.transform!=='mask')current.button.textContent=(current.name?current.name+' · ':'')+text.slice(0,32)
 busy=true;reply=null;refresh()
 add(text,'user');input.value=''
 const {id,prompt,enabled,steps,transform}=current
 try{await post({action:'prompt',session:id,text,transform,prompt,enabled,steps,web:$('#web').checked,terminal:$('#terminal').checked})}
 catch{busy=false;refresh();input.value=text;add('送信できませんでした。')}
}
$('#fresh').onclick=()=>fresh()
$('#exit').onclick=async()=>{
 if(!confirm('会話を終了しますか？ この画面の履歴は消えます。'))return
 events.close()
 await post({action:'exit'})
 document.body.replaceChildren('Alocal を終了しました。')
}
submit.onclick=ask
input.onkeydown=e=>{
 if(e.key==='Enter'&&!e.shiftKey&&!e.isComposing&&e.keyCode!==229){
   e.preventDefault()
   if(!busy&&!e.repeat)ask()
 }
}
const library=$('#library'),editor=$('#editor')
let items=[],editing
function shortcuts(){
 const list=$('#shortcuts')
 list.replaceChildren()
 for(const item of items.slice(0,4)){
   const button=document.createElement('button')
   button.textContent=item.name
   button.title=item.name
   button.disabled=busy
   button.onclick=()=>fresh(item)
   list.append(button)
 }
}
$('#toggle').onclick=()=>document.body.classList.toggle('collapsed')
function render(){
 shortcuts()
 const cards=$('#cards')
 cards.replaceChildren()
 for(const agent of items){
   if(!agent.name.toLowerCase().includes($('#filter').value.trim().toLowerCase()))continue
   const card=document.createElement('article')
   function part(tag,text,action){
     const element=document.createElement(tag)
     element.textContent=text
     if(action)element.onclick=action
     card.append(element)
   }
   part('strong',agent.name)
   part('small',agent.transform?'ローカル変換':agent.enabled?'自律実行':'指示のみ')
   part('p',agent.prompt||'システムプロンプト未設定')
   part('button','編集',()=>edit(agent))
   part('button','複製',()=>edit({...agent,id:null,name:agent.name.slice(0,34)+' のコピー'}))
   part('button','削除',async()=>{
     if(!confirm('「'+agent.name+'」を削除しますか？ 開始済みの会話には影響しません。'))return
     try{items=await post({action:'deleteAgent',id:agent.id});render()}catch{alert('削除できませんでした。')}
   })
   part('button','会話を開始',()=>{library.close();fresh(agent)})
   cards.append(card)
 }
 if(!cards.childElementCount)cards.textContent=items.length?'一致する名前がありません。':'「新規作成」で最初のエージェントを作成しましょう。'
}
$('#manage').onclick=async()=>{
 try{
   items=await post({action:'listAgents'})
   $('#filter').value=''
   render()
   library.showModal()
 }catch{alert('エージェントを読み込めませんでした。')}
}
$('#filter').oninput=render
$('#close').onclick=()=>library.close()
$('#create').onclick=()=>edit({name:'',enabled:true,prompt:'',steps:''})
$('#fromChat').onclick=()=>edit({...current,id:null,name:''})
$('#profile').onclick=()=>edit(null)
function edit(agent){
 editing=agent
 const data=agent||current
 $('#enabled').parentElement.hidden=$('#steps').parentElement.hidden=!!data.transform
 $('#title').textContent=agent?(agent.id?'エージェントを編集':'新しいエージェント'):'この会話の指示'
 $('#nameLabel').hidden=!agent
 $('#name').value=data.name||''
 $('#prompt').value=data.prompt;$('#enabled').checked=data.enabled;$('#steps').value=data.steps
 $('#apply').textContent=agent?'保存':'適用'
 editor.showModal()
}
$('form').onsubmit=async e=>{
 e.preventDefault()
 if(e.submitter?.value!=='ok'){editor.close();return}
 const data={prompt:$('#prompt').value,enabled:$('#enabled').checked,steps:$('#steps').value}
 if(data.steps.split('\n').filter(s=>s.trim()).length>5){alert('手順は5行までです。');return}
 if(editing){
   const name=$('#name').value.trim()
   if(!name||items.some(a=>a.id!==editing.id && a.name.toLowerCase()===name.toLowerCase())){alert('未使用の名前を入力してください。');return}
   $('#apply').disabled=true
   try{
     items=await post({action:'saveAgent',id:editing.id,name,transform:editing.transform,...data})
     $('#filter').value=''
     render()
   }catch{alert('保存できませんでした。');return}
   finally{$('#apply').disabled=false}
 }else Object.assign(current,data)
 editor.close()
 refresh()
}
fresh()
post({action:'listAgents'}).then(list=>{items=list;shortcuts()}).catch(()=>status('一覧を読み込めませんでした'))
const events=new EventSource('/events/'+token)
events.onerror=()=>{ready=false;refresh();status('接続が切れました。Alocal.cmd を開き直してください。');events.close()}
events.onmessage=({data})=>{
 const {type,text}=JSON.parse(data)
 switch(type){
 case 'model':model.value=activeModel=text;break
 case 'modelProgress':status(text);$('#cancelModel').hidden=!text.includes('%');break
 case 'modelError':alert(text);break
 case 'ready':$('#cancelModel').hidden=true;ready=true;status('ローカル');break
 case 'stage':status(text);break
 case 'text':reply??=add('');reply.textContent+=text;chat.scrollTop=chat.scrollHeight;break
 case 'activity':add(text,'activity');reply=null;break
 case 'discard':reply?.remove();reply=null;break
 case 'confirm':post({action:'approve',ok:confirm('次の操作を許可しますか？\n'+text)});break
 case 'sources':
   for(const item of JSON.parse(text)){
     if(!item.url.startsWith('https://'))continue
     const a=document.createElement('a')
     a.rel='noopener noreferrer';a.target='_blank';a.href=item.url;a.textContent=item.title
     add('','activity').append(a)
   }
   break
 case 'fatal':ready=false;busy=false;status('起動エラー');add(text);break
 case 'notice':case 'error':case 'limit':add(text);break
 case 'done':{
   if(reply?.textContent){
     const answer=reply.textContent
     const copy=document.createElement('button')
     copy.className='copy'
     copy.textContent='コピー'
     copy.onclick=async()=>{
       try{await navigator.clipboard.writeText(answer);copy.textContent='コピーしました'}
       catch{copy.textContent='手動でコピーしてください'}
     }
     current.view.append(copy)
     chat.scrollTop=chat.scrollHeight
   }
   busy=false;reply=null;status('ローカル');input.focus();break
 }
 }
 refresh()
}
