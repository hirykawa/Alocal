'use strict'
const $=selector=>document.querySelector(selector)
const token=location.hash.slice(1),input=$('#input'),submit=$('#submit'),chat=$('section')
const threads=[]
let current,reply,ready=false,busy=false
function status(text){$('#status').textContent=text}
function refresh(){
 submit.disabled=!ready
 submit.textContent=busy?'停止':'送信 ↵'
 for(const el of document.querySelectorAll('nav button,#profile,#fresh,#terminal,#web'))el.disabled=busy
 $('#profile').textContent=current.enabled?'エージェント ON':current.prompt?'指示を設定済み':'エージェント設定'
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
function fresh(){
 const thread={id:crypto.randomUUID(),button:document.createElement('button'),view:document.createElement('article'),prompt:'',steps:'',enabled:false,web:false,terminal:false,draft:''}
 thread.button.textContent='新しい会話'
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
 chat.scrollTop=chat.scrollHeight
 return p
}
async function post(body){
 const r=await fetch('/action',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(body)})
 if(!r.ok)throw Error('送信できませんでした。')
}
async function ask(){
 if(!ready)return
 if(busy){await post({action:'stop'});return}
 const text=input.value.trim()
 if(!text)return
 if(!current.view.childElementCount)current.button.textContent=text.slice(0,32)
 busy=true;reply=null;refresh()
 add(text,'user');input.value=''
 const {id,prompt,enabled,steps}=current
 try{await post({action:'prompt',session:id,text,prompt,enabled,steps,web:$('#web').checked,terminal:$('#terminal').checked})}
 catch{busy=false;refresh();input.value=text;add('送信できませんでした。')}
}
$('#fresh').onclick=fresh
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
$('#profile').onclick=()=>{
 $('#prompt').value=current.prompt;$('#enabled').checked=current.enabled;$('#steps').value=current.steps
 $('dialog').showModal()
}
$('form').onsubmit=e=>{
 if(e.submitter.value!=='ok')return
 const steps=$('#steps').value
 if(steps.split('\n').filter(s=>s.trim()).length>5){e.preventDefault();alert('手順は5行までです。');return}
 Object.assign(current,{prompt:$('#prompt').value,enabled:$('#enabled').checked,steps})
 refresh()
}
fresh()
const events=new EventSource('/events/'+token)
events.onerror=()=>{ready=false;refresh();status('接続が切れました。Alocal.cmd を開き直してください。');events.close()}
events.onmessage=({data})=>{
 const {type,text}=JSON.parse(data)
 switch(type){
 case 'ready':ready=true;status('ローカル');break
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
 case 'done':busy=false;reply=null;status('ローカル');input.focus();break
 }
 refresh()
}
