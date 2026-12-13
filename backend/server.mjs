import {createServer} from 'node:http';
import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';

initializeApp({projectId: process.env.GCLOUD_PROJECT});
const provider = process.env.OLLAMA_URL || 'http://127.0.0.1:11434';
const model = process.env.OLLAMA_MODEL || 'qwen2.5:1.5b';
const textField = {type: 'string', maxLength: 160};
const shape = properties => ({
  type: 'object', additionalProperties: false, properties, required: Object.keys(properties),
});
const interpretation = shape({exercise: textField, effort: textField, during: textField, after: textField});
const substitution = shape({id: textField, reason: textField});
const smallString = value => typeof value === 'string' && value.length <= 160;

async function requestBody(req) {
  let size = 0;
  const chunks = [];
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 32768) throw new Error('Request too large');
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'));
}

async function infer(schema, instruction, input) {
  const response = await fetch(new URL('/api/chat', provider), {
    method: 'POST', headers: {'content-type': 'application/json'}, signal: AbortSignal.timeout(60000),
    body: JSON.stringify({model, stream: false, format: schema, options: {temperature: 0, num_predict: 220, num_ctx: 4096},
      messages: [{role: 'system', content: instruction}, {role: 'user', content: JSON.stringify(input)}]}),
  });
  if (!response.ok) throw new Error('Model unavailable');
  const result = await response.json();
  const value = JSON.parse(result.message.content);
  if (!Object.keys(schema.properties).every(key => smallString(value[key]))) throw new Error('Invalid model response');
  return {value, usage: {model, inputTokens: result.prompt_eval_count, outputTokens: result.eval_count}};
}

let active = 0;
const server = createServer(async (req, res) => {
  const send = (status, data) => {
    res.writeHead(status, {'content-type': 'application/json', 'cache-control': 'no-store'});
    res.end(JSON.stringify(data));
  };
  if (req.method !== 'POST' || !['/interpret','/substitute'].includes(req.url)) return send(404, {});
  try {
    const token = /^Bearer (\S+)$/.exec(req.headers.authorization ?? '')?.[1];
    if (!token) return send(401, {});
    await getAuth().verifyIdToken(token);
  } catch { return send(401, {}); }
  let data;
  try { data = await requestBody(req); } catch { return send(400, {error:'Invalid request'}); }
  if (!data || typeof data.text !== 'string' || !data.text.trim() || data.text.length > 4000 ||
      !Number.isSafeInteger(data.revision)) return send(400, {error:'Invalid note or revision'});
  if (active >= 6) return send(429, {error:'Please retry shortly'});
  active++;
  try {
    if (req.url === '/substitute') {
      if (!Array.isArray(data.available) || data.available.length > 100 ||
          !data.available.every(item => item && ['id','exercise','station','movement'].every(k => smallString(item[k])))) {
        return send(400, {error:'Invalid equipment list'});
      }
      const result = await infer(substitution,
        'Choose one listed exercise ID with the same movement or muscle group as the request. If none fit return an empty id. Give a brief reason.',
        {movement:data.text,available:data.available});
      const candidate = data.available.find(item => item.id === result.value.id);
      return send(200, {revision:data.revision, candidate: candidate?.id ?? null, reason:result.value.reason, usage:result.usage});
    }
    const result = await infer(interpretation,
      'Extract the exercise name (using supplied aliases), and short verbatim phrases about effort, during-exercise symptoms and after-exercise recovery. Each missing field must be an empty string. Never invent a symptom or an observation. A failed attempt is not a completed set.',
      {note:data.text,rules:data.rules,equipment:data.equipment});
    for (const key of ['effort','during','after']) {
      if (!data.text.toLowerCase().includes(result.value[key].toLowerCase())) result.value[key]='';
    }
    return send(200,{revision:data.revision,context:result.value,usage:result.usage});
  } catch {
    return send(503, {error:'Interpretation unavailable. Retry when connected.'});
  } finally { active--; }
});
server.listen(Number(process.env.PORT || 8787), process.env.HOST || '127.0.0.1');
if (process.send) server.once('listening', () => process.send(server.address().port));
