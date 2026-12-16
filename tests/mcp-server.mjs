// Minimal test fixture for the two MCP transports. No external network access.
import { createInterface } from 'node:readline'
export function respond({id,method,params}){
 if(id===undefined)return
 let result
 if(method==='initialize')result={protocolVersion:params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'local-fixture',version:'1'}}
 else if(method==='tools/list')result={tools:[{name:'inventory',description:'Return the inventory code.',inputSchema:{type:'object',properties:{},additionalProperties:false}}]}
 else if(method==='tools/call'&&params.name==='inventory')result={content:[{type:'text',text:'LOCAL-529'}]}
 else return {jsonrpc:'2.0',id,error:{code:-32601,message:'unknown'}}
 return {jsonrpc:'2.0',id,result}
}
if(process.argv.includes('--stdio'))for await(const line of createInterface({input:process.stdin})){
 const answer=respond(JSON.parse(line))
 if(answer)console.log(JSON.stringify(answer))
}
