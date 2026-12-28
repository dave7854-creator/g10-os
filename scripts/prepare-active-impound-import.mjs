import {readFileSync,writeFileSync} from 'node:fs';
import {parseImpoundCsv} from '../src/towing/impoundCsv.mjs';
try {
 if(process.argv.length!==4)throw new Error('arguments');
 const rows=parseImpoundCsv(readFileSync(process.argv[2],'utf8'));
 if(!rows.length)throw new Error('empty');
 const quote=v=>'"'+v.replaceAll('"','""')+'"';
 const out='source_call_id,original_values\r\n'+rows.map(row=>[row[0],JSON.stringify(row)].map(quote).join(',')).join('\r\n')+'\r\n';
 writeFileSync(process.argv[3],out,{flag:'wx',mode:0o600});
 console.log(JSON.stringify({recordCount:rows.length,fieldCount:14}));
} catch {console.error('Invalid input or output already exists. Verify exact header and unique Call #; no records printed.');process.exitCode=1;}
