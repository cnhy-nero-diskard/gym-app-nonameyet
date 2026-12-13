// Stand in for the model endpoint used by pending_review_test.dart.
import {createServer} from 'node:http';

createServer(async (request, response) => {
  let body = '';
  for await (const chunk of request) body += chunk;
  const {text, revision} = JSON.parse(body || '{}');
  if (request.method !== 'POST' || request.url !== '/interpret' ||
      text !== 'Bench press 10kg 12rps (easy)') {
    response.writeHead(404).end();
    return;
  }
  response.writeHead(200, {'content-type': 'application/json'});
  response.end(JSON.stringify({
    revision,
    context: {exercise: 'Bench press', effort: 'easy', during: '', after: ''},
  }));
}).listen(8787, '127.0.0.1');
