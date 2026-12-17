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
import {fromBrowser,rank,yahooResults} from '../search.mjs'
test('require query relevance before sending results to the model',()=>{
 const html='<div id="web"><ol><li><a href="https://www.example.org/">Sample<b>Tech</b></a><div>Software company</div></li></ol></div>'
 const hits=yahooResults(html)
 assert.equal(hits[0].title,'SampleTech')
 assert.equal(rank('SampleTech',hits).length,1)
 assert.equal(rank('東京 天気',hits).length,0)
 assert.equal(fromBrowser('SampleTech を調べて',[...hits,...hits,{title:'Unrelated',url:'https://invalid.example.org'}]).length,1)
 assert.equal(rank('LFM3-1.7B',[{title:'LFM',summary:'',url:'https://example.org/'}]).length,0)
})
