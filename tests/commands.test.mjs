import test from 'node:test'
import assert from 'node:assert/strict'
import {automaticCommand} from '../commands.mjs'
import {runCommand} from '../tools.mjs'

test('curl auto-approval requires explicit opt-in and builds literal arguments',()=>{
 const cmd='curl -fsSL --max-time 10 "https://wttr.in/Tokyo?format=3"'
 assert.equal(automaticCommand(cmd),null)
 const argv=automaticCommand(cmd,['curl'])
 assert.deepEqual(argv.slice(0,3),['/usr/bin/curl','-q','--globoff'])
 assert.deepEqual(argv.slice(-2),['--','https://wttr.in/Tokyo?format=3'])
 assert.ok(automaticCommand("/usr/bin/curl -I 'https://example.org/?a=1&b=2'",['curl']))
})
test('other operations always require confirmation',()=>{
 for(const line of ['curl -o out https://example.org','curl -d @file https://example.org',
   'curl -K settings https://example.org','curl -H "Authorization: secret" https://example.org',
   'curl file:///etc/hosts','curl http://example.org','curl https://localhost',
   'curl https://127.0.0.1','curl https://a:b@example.org','curl https://example.org | cat',
   'curl https://example.org;pwd','curl https://example.org\npwd','curl https://example.org>file',
   'curl https://example.org/$(pwd)','curl https://example.org &','curl https://example.org https://example.com',
   'pwd && pwd','sw_vers -help','other']) assert.equal(automaticCommand(line,['curl','pwd','sw_vers','other']),null,line)
})
test('fixed presets use absolute executable paths and respect removal',async()=>{
 for(const cmd of ['pwd','df -h /','sw_vers','whoami','uname -m']){
   assert.equal(automaticCommand(cmd,[]),null)
   assert.ok(automaticCommand(cmd,[cmd])[0].startsWith('/'))
   assert.equal(JSON.parse(await runCommand(cmd,'',undefined,5000,[cmd])).exitCode,0)
 }
})
