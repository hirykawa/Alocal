function clean(text='') {
 return text.replace(/<[^>]*>/g,' ').replace(/&(#x[\da-f]+|#\d+|amp|lt|gt|quot|apos|nbsp);/gi,(_,s)=>{
   if(s.startsWith('#')) {
     const n=s[1]==='x'?parseInt(s.slice(2),16):Number(s.slice(1))
     return n<=0x10ffff?String.fromCodePoint(n):''
   }
   return ({amp:'&',lt:'<',gt:'>',quot:'"',apos:"'",nbsp:' '})[s.toLowerCase()]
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
export function queryFor(text){
 return text.trim().replace(/^(?:web|ウェブ|ネット)で(?:検索して|調べて)?[：:、 ]*/i,'')
  .replace(/(?:について|を|に関して)?(?:詳しく)?(?:教えて|調べて|検索して|まとめて|調査して)(?:ください)?[。？?！! ]*$/,'').trim().slice(0,240) || text.trim().slice(0,240)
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
 const web=get('https://www.bing.com/search?setlang=ja-JP&cc=jp&q='+q,signal).then(parseResults).catch(()=>[])
 const news=/ニュース|速報|最新|話題|news/i.test(query)
 const extra=news?get('https://news.google.com/rss/search?hl=ja&gl=JP&ceid=JP:ja&q='+q,signal).then(xml=>
   xml.split('<item>').slice(1,5).map(item=>source(item.match(/<link>(.*?)<\/link>/)?.[1],item.match(/<title>(.*?)<\/title>/)?.[1],item.match(/<pubDate>(.*?)<\/pubDate>/)?.[1])).filter(Boolean)).catch(()=>[]):[]
 const [main,articles]=await Promise.all([web,extra])
 let hits=[...articles.slice(0,2),...main,...articles.slice(2)]
 if(!hits.length&&!signal.aborted){
   try {
     const json=JSON.parse(await get('https://ja.wikipedia.org/w/api.php?action=query&list=search&format=json&srsearch='+q,signal))
     hits=json.query.search.map(x=>source('https://ja.wikipedia.org/wiki/'+encodeURIComponent(x.title),x.title,x.snippet)).filter(Boolean)
   }catch{}
 }
 signal.throwIfAborted()
 const urls=new Set(),counts=new Map()
 return hits.filter(x=>{
   const host=new URL(x.url).hostname
   if(urls.has(x.url)||(counts.get(host)||0)>=2)return false
   urls.add(x.url);counts.set(host,(counts.get(host)||0)+1);return true
 }).slice(0,5)
}
