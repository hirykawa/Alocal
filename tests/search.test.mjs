import test from 'node:test'
import assert from 'node:assert/strict'
import {queryFor,parseResults,search} from '../search.mjs'
test('only send the current search request, capped to 240 characters',()=>{
 assert.equal(queryFor('Webで富士山について教えて。'),'富士山')
 assert.equal(queryFor('a'.repeat(250)).length,240)
})
test('unwrap Bing destinations and exclude unsafe source links',()=>{
 const entry=url=>'<li class="b_algo"><h2><a href="'+url+'">A &amp; B</a></h2><p>テスト</p></li>'
 const url='https://example.org/docs'
 assert.deepEqual(parseResults(entry('https://www.bing.com/ck/a?u=a1'+Buffer.from(url).toString('base64url'))+entry('file:///tmp')+entry('javascript:alert(1)')+entry('https://user:pass@example.org/')),[{title:'A & B',summary:'テスト',url}])
})
test('search limits duplicate hosts, supports news and respects stop',async t=>{
 const xml='<item><title>News</title><link>https://news.google.com/test</link><pubDate>today</pubDate></item>'
 const page=[1,1,2,3].map(i=>'<li class="b_algo"><h2><a href="https://example.org/'+i+'">Info</a></h2><p>Body</p></li>').join('')
 t.mock.method(global,'fetch',async url=>new Response(url.includes('news.google')?xml:page))
 const results=await search('ニュース',new AbortController().signal)
 assert.equal(results.length,3)
 assert.equal(results[0].title,'News')
 await assert.rejects(search('stop',AbortSignal.abort()))
})
