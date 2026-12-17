function clean(text='') {
 return text.replace(/<[^>]*>/g,'').replace(/&(#x[\da-f]+|#\d+|amp|lt|gt|quot|apos|nbsp|middot);/gi,(_,s)=>{
   if(s.startsWith('#')) {
     const n=s[1]==='x'?parseInt(s.slice(2),16):Number(s.slice(1))
     return n<=0x10ffff?String.fromCodePoint(n):''
   }
   return ({amp:'&',lt:'<',gt:'>',quot:'"',apos:"'",nbsp:' ',middot:'・'})[s.toLowerCase()]
 }).replace(/\s+/g,' ').trim()
}
function source(href,title,summary) {
 try {
   let u=new URL(clean(href))
   if(u.hostname==='www.bing.com' && u.pathname==='/ck/a'){
     const encoded=u.searchParams.get('u')
     if(!encoded?.startsWith('a1'))return
     u=new URL(Buffer.from(encoded.slice(2),'base64url').toString())
   }
   if(u.protocol!=='https:'||u.username||u.password||!title||u.href.length>2048)return
   u.hash=''
   return {url:u.href,title:clean(title).slice(0,150),summary:clean(summary).slice(0,420)}
 } catch {}
}
export function parseResults(html){
 return html.split(/<li\b[^>]*class=["']b_algo\b[^>]*>/i).slice(1).map(chunk=>{
   const link=chunk.match(/<h2\b[^>]*>\s*<a\b[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/i)
   return link && source(link[1],link[2],chunk.match(/<p\b[^>]*>([\s\S]*?)<\/p>/i)?.[1])
 }).filter(Boolean)
}
export function yahooResults(html){
 const web=html.split(/id=["']web["']/i)[1]?.split('</ol>')[0] || ''
 return web.split(/<li\b[^>]*>/i).slice(1).map(item=>{
   const link=item.match(/<a\b[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/i)
   return link && source(link[1],link[2],item.match(/<div\b[^>]*>([\s\S]*?)<\/div>/i)?.[1])
 }).filter(Boolean)
}
export function queryFor(text){
 const q=text.trim().normalize('NFKC')
   .replace(/^(?:web|ウェブ|ネット|ブラウザ|Google|グーグル)(?:で|を使って)(?:検索して|調べて)?[:、 ]*/i,'')
   .replace(/[。?!、 ]+$/,'')
   .replace(/(?:について|に関して|を|って|とは|は)?(?:詳しく|簡単に|わかりやすく)?(?:教えて|調べて|検索して|まとめて|調査して|知りたい|開いて|探して)(?:ください|ほしい|下さい|くれる)?$/,'')
   .replace(/(?:って何|とは何ですか|とは|について|って|は|を|ですか)$/,'')
   .replace(/株式会社|有限会社/g,' ').replace(/(今日|明日|現在|最新|最近)の/g,'$1 ')
   .replace(/の(?=事業|会社|公式|料金|価格|高さ|標高|天気|気温|概要|ニュース|最新|使い方|営業|評判|株価)/g,' ')
   .replace(/[「」『』]/g,' ').replace(/\s+/g,' ').trim()
 return [...(q||text.trim())].slice(0,240).join('')
}
const fold=s=>s.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]/gu,'')
const segmenter=new Intl.Segmenter('ja',{granularity:'word'})
function terms(q){
 const items=Array.from(segmenter.segment(q),x=>x.isWordLike?fold(x.segment):'')
 const filtered=items.filter(x=>x.length>=2&&!/^(今日|本日|現在|最新|公式|サイト|について|教え|調べ|ください|ほしい|検索|会社|株式|事業|内容|概要|情報|最近|明日|どんな|です|ます|ニュース|news|the|and|what|how|for|site)$/.test(x))
 return [...new Set(filtered)]
}
export function rank(query,hits){
 const site=query.match(/\bsite:([\w.-]+)/i)?.[1]?.toLowerCase()
 const core=terms(query.replace(/\bsite:[\w.-]+/ig,''))
 const required=core.filter(w=>/[a-z]/.test(w)&&w.length>2&&!['github','youtube','google'].includes(w))
 const scored=[]
 for(const [index,hit] of hits.entries()){
   if(!hit)continue
   const host=new URL(hit.url).hostname
   if(site && host!==site&&!host.endsWith('.'+site))continue
   const title=fold(hit.title+' '+host),body=title+fold(hit.summary+' '+hit.url)
   const count=core.filter(w=>body.includes(w)).length
   if(core.length && (count<Math.ceil(core.length*0.5)||!required.every(w=>body.includes(w))))continue
   if(!core.length&&!site&&fold(query)&&!body.includes(fold(query))&&!/^(ニュース|速報|最新|news)$/i.test(query))continue
   const japanese=/[ぁ-んァ-ヶ一-龠]/.test(hit.summary)
   const official=core.some(w=>host.split('.').includes(w)) || /公式サイト/.test(hit.title)
   const jobs=/過去求人|求人情報|採用情報|採用サイト/.test(hit.title)&&!/求人|採用/.test(query)
   const score=(official?5:0)-(jobs?4:0)+(japanese?2.5:0)+count*3+core.filter(w=>title.includes(w)).length*2+(host.endsWith('.go.jp')?1:0)+(hit.summary?1:0)-index*0.25
   scored.push({hit,score})
 }
 return scored.sort((a,b)=>b.score-a.score).map(x=>x.hit)
}
async function get(url,signal) {
 const r=await fetch(url,{signal:AbortSignal.any([signal,AbortSignal.timeout(8500)]),headers:{'Accept-Language':'ja,en;q=0.6'}})
 if(!r.ok) throw Error('unavailable')
 let content='',size=0
 const decoder=new TextDecoder()
 for await(const chunk of r.body){
   size+=chunk.length
   if(size>2500000)break
   content+=decoder.decode(chunk,{stream:true})
 }
 return content
}
export async function search(text,signal){
 const query=queryFor(text),q=encodeURIComponent(query)
 const web=get('https://search.yahoo.co.jp/search?p='+q,signal).then(yahooResults).catch(()=>[])
 const news=/ニュース|速報|最新|話題|news/i.test(query)
 const extra=news?get('https://news.google.com/rss/search?hl=ja&gl=JP&ceid=JP:ja&q='+q,signal).then(xml=>
   xml.split('<item>').slice(1,5).map(item=>source(item.match(/<link>(.*?)<\/link>/)?.[1],item.match(/<title>(.*?)<\/title>/)?.[1],item.match(/<pubDate>(.*?)<\/pubDate>/)?.[1])).filter(Boolean)).catch(()=>[]):[]
 const [main,articles]=await Promise.all([web,extra])
 let hits=rank(query,main)
 if(hits.length<3){
   const more=await get('https://www.bing.com/search?setlang=ja-JP&cc=jp&q='+q,signal).then(parseResults).catch(()=>[])
   hits=rank(query,[...main,...more])
 }
 const current=rank(query,articles)
 hits=[...current.slice(0,2),...hits,...current.slice(2)]
 if(!hits.length&&!signal.aborted){
   try {
     const json=JSON.parse(await get('https://ja.wikipedia.org/w/api.php?action=query&list=search&format=json&srsearch='+q,signal))
     hits=rank(query,json.query.search.map(x=>source('https://ja.wikipedia.org/wiki/'+encodeURIComponent(x.title),x.title,x.snippet)).filter(Boolean))
   }catch{}
 }
 signal.throwIfAborted()
 return distinct(hits)
}
export function fromBrowser(query,rows,limit=5){
 const filtered=rank(queryFor(query),rows.map(x=>source(x.url,x.title,x.summary)))
 return distinct(filtered,limit)
}
function distinct(hits,limit=5){
 const urls=new Set(),counts=new Map()
 return hits.filter(x=>{
   const host=new URL(x.url).hostname
   const redirect=/^(www\.)?google\.(com|co\.jp)$/.test(host)&&new URL(x.url).pathname==='/url'
   if(urls.has(x.url)||(!redirect&&(counts.get(host)||0)>=2))return false
   urls.add(x.url);counts.set(host,(counts.get(host)||0)+1);return true
 }).slice(0,limit)
}
