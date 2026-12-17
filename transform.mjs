// Mask common structured identifiers locally before the language model sees the text.
export function maskIdentifiers(text){
 return text.replace(/[\w.%+-]+@[\w.-]+\.[a-z]{2,}/gi,'[メール]')
  .replace(/(?<![0-9０-９])(?:\+81[- ]?|[0０])[0-9０-９]{1,4}[-ー－ ]?[0-9０-９]{2,4}[-ー－ ]?[0-9０-９]{4}(?![0-9０-９])/g,'[電話番号]')
  .replace(/(?<![0-9０-９])(?:〒\s*)?[0-9０-９]{3}[-ー－][0-9０-９]{4}(?![0-9０-９-])/g,'[郵便番号]')
  .replace(/(?<!\d)(?:\d[ -]?){11,18}\d(?!\d)/g,'[ID]')
  .replace(/(氏名|お名前|住所|生年月日)([：:]\s*)[^\n、。；,\t\[ ]+(?:[ 　](?!\S+[：:])[^\n、。；,\t\[ ]+)?/gu,'$1$2[$1]')
}

export function applyMasks(source,output){
 const values=JSON.parse(output)
 if(!Array.isArray(values))throw Error('Invalid mask list')
 // Only allow removal of literal spans. Never replace the document with generated text.
 const spans=[...new Set(values.filter(v=>typeof v==='string' && v.trim() && !/[\[\]\n]/.test(v) && source.includes(v)))]
 spans.sort((a,b)=>b.length-a.length)
 if(!spans.length)return source
 const escaped=spans.map(s=>s.replace(/[.*+?^${}()|[\]\\]/g,'\\$&'))
 return source.replace(new RegExp(escaped.join('|'),'gu'),'[非公開]')
}
