import {test} from 'node:test'
import assert from 'node:assert/strict'
import {applyMasks,maskIdentifiers} from '../transform.mjs'

test('mask structured data before inference',()=>{
 assert.equal(maskIdentifiers('氏名：山田 太郎、090-1234-5678、a+b@example.com、〒123-4567。明日15時。'),'氏名：[氏名]、[電話番号]、[メール]、[郵便番号]。明日15時。')
 assert.equal(maskIdentifiers('03-1234-5678 ０９０１２３４５６７８'),'[電話番号] [電話番号]')
})
test('only replace literal spans of original text',()=>{
 assert.equal(applyMasks('山田太郎は山田さんとa.bへ。aXb','["山田","山田太郎","a.b","余計な説明"]'),'[非公開]は[非公開]さんと[非公開]へ。aXb')
 assert.throws(()=>applyMasks('原文','invalid'))
})
test('protect labeled IDs and preserve ordinary schedules and budgets',()=>{
 const s=maskIdentifiers('社員番号はAB-345です。締切は今週金曜、予算は30万円。')
 assert.equal(applyMasks(s,'["今週金曜","30万円"]'),'社員番号は[ID]です。締切は今週金曜、予算は30万円。')
})
