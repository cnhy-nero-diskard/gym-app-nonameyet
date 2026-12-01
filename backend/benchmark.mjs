// Run against a local authenticated model server and disposable Firebase emulators.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
const endpoint='http://127.0.0.1:8787/interpret';
assert.equal((await fetch(endpoint,{method:'POST'})).status,401);
const credentials={email:`${randomUUID()}@example.test`,password:randomUUID(),returnSecureToken:true};
const auth=await fetch('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo',{
  method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(credentials)});
assert.ok(auth.ok);
const {idToken}=await auth.json();
for (const [text,exercise] of [
  ['Plated seated row 26.3x28.8x31.3kg 12x12x10rps','Plated seated row'],
  ['Bench press 10kg 12x12rps (nowhere close to 1 rep with 20kg)','Bench press'],
  ['Cable lateral raise 5kg 10rps (painful but no lingering aches)','Cable lateral raise'],
]) {
  const before=performance.now();
  const response=await fetch(endpoint,{method:'POST',headers:{'content-type':'application/json',authorization:`Bearer ${idToken}`},
    body:JSON.stringify({text,revision:1,rules:{},equipment:[]})});
  assert.equal(response.status,200);
  const result=await response.json();
  assert.equal(result.revision,1);
  console.log(JSON.stringify({exercise,seconds:Number(((performance.now()-before)/1000).toFixed(2)),
    nameMatch:exercise.toLowerCase()===result.context.exercise.toLowerCase(),context:result.context,...result.usage}));
}
