const fs = require('fs');
const html = fs.readFileSync('index.html', 'utf8');
const js = fs.readFileSync('app.js', 'utf8');

const regex = /document\.getElementById\(['"]([^'"]+)['"]\)/g;
let match;
let errors = 0;
while((match = regex.exec(js)) !== null) {
  const id = match[1];
  if(!html.includes('id=\"' + id + '\"') && !html.includes('id=\'' + id + '\'')) {
    console.log('MISSING ID IN HTML:', id);
    errors++;
  }
}
if(errors===0) console.log('All IDs OK');
