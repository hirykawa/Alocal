// Mask common structured identifiers locally before the language model sees the text.
export function maskIdentifiers(text){
 return text.replace(/[\w.%+-]+@[\w.-]+\.[a-z]{2,}/gi,'[メール]')
  .replace(/(?<![0-9０-９])(?:\+81[- ]?|[0０])[0-9０-９]{1,4}[-ー－ ]?[0-9０-９]{2,4}[-ー－ ]?[0-9０-９]{4}(?![0-9０-９])/g,'[電話番号]')
  .replace(/(?<![0-9０-９])(?:〒\s*)?[0-9０-９]{3}[-ー－][0-9０-９]{4}(?![0-9０-９-])/g,'[郵便番号]')
  .replace(/(?<!\d)(?:\d[ -]?){11,18}\d(?!\d)/g,'[ID]')
  .replace(/(社員番号|会員番号|顧客ID|社員ID|会員ID)([：:は 　]*)([A-Za-z0-9][A-Za-z0-9_-]*)/gu,'$1$2[ID]')
  .replace(/(氏名|お名前|住所|生年月日)([：:]\s*)[^\n、。；,\t\[ ]+(?:[ 　](?!\S+[：:])[^\n、。；,\t\[ ]+)?/gu,'$1$2[$1]')
}

function isScheduleOrAmount(value){
 return /^(?:今週|来週|再来週|先週)?[月火水木金土日]曜(?:日)?$|^(?:本日|今日|昨日|明日|明後日|来月|今月|今週|来週)$|^[¥￥]?[0-9０-９.,]+(?:千|万|億)?円$|^[0-9０-９]{1,2}時(?:半|[0-9０-９]{1,2}分)?$/u.test(value.trim())
}

export function applyMasks(source,output){
 const values=JSON.parse(output)
 if(!Array.isArray(values))throw Error('Invalid mask list')
 // Only allow removal of literal spans. Never replace the document with generated text.
 const spans=[...new Set(values.filter(v=>typeof v==='string' && v.trim() && !isScheduleOrAmount(v) && !/[\[\]\n]/.test(v) && source.includes(v)))]
 spans.sort((a,b)=>b.length-a.length)
 if(!spans.length)return source
 const escaped=spans.map(s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&'))
 return source.replace(new RegExp(escaped.join('|'),'gu'),'[非公開]')
}

// Keep the source separate from the examples in the editable system prompt.
export function transformInput(kind,text){
 if(kind==='mail'){
   let hint=''
   if(!/[。！？!?]\s*\S/.test(text)){
     if(/(?:する|やる|送る|行く|伝える|出す|返す|見る|確認する)(?:よ|ね|から|予定)?[。！!]*$/.test(text))
       hint='書き手自身が行う予定です。依頼形にはしません。'
     else if(/[？?]$|できる$|いつ.*そう$/.test(text))
       hint='質問のままにして、答えを書きません。'
     else if(/(?:して|って|んで|てほしい|てね)[。！!]*$/.test(text))
       hint='相手への依頼です。「〜していただけますか。」の形で書きます。'
   }
   return '次の原文を敬語に変換してください。回答や補足は不要です。'+hint+'\n原文：'+text+'\n敬語：'
 }
 if(kind==='slack')return text
 const label=kind==='mask'?'出力':'議事録'
 return '原文：'+text+'\n'+label+'：'
}
