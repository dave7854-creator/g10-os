import {readFileSync,writeFileSync} from 'node:fs';
export function parseHistoryCsv(input,required){
 const text=input.replace(/^\uFEFF/,'');const rows=[];let row=[],field='',quoted=false,closed=false;
 const finishField=()=>{row.push(field);field='';closed=false;};
 const finishRow=()=>{finishField();rows.push(row);row=[];};
 for(let i=0;i<text.length;i++){const c=text[i];
  if(quoted){if(c==='"'){if(text[i+1]==='"'){field+='"';i++;}else{quoted=false;closed=true;}}else field+=c;continue;}
  if(c==='"'&&!field&&!closed){quoted=true;continue;}if(c===','){finishField();continue;}
  if(c==='\r'||c==='\n'){if(c==='\r'&&text[i+1]==='\n')i++;finishRow();continue;}
  if(closed||c==='"')throw Error('Malformed CSV');field+=c;
 }
 if(quoted)throw Error('Malformed CSV');if(field||row.length||closed)finishRow();
 const headers=rows.shift()??[];if(!headers.length||new Set(headers).size!==headers.length||headers.some(h=>!h)||required.some(h=>!headers.includes(h)))throw Error('Invalid headers');
 return rows.map(values=>{if(values.length!==headers.length)throw Error('Invalid row width');return Object.fromEntries(headers.map((h,i)=>[h,values[i]]));});
}
const id=(value,optional=false)=>{const s=String(value??'').trim();if(optional&&(s===''||s.toUpperCase()==='NULL'))return '';if(!/^\d+$/.test(s))throw Error('Invalid source key');return s;};
export function mapHistory(orderCsv,lineCsv){
 const orders=parseHistoryCsv(orderCsv,['WorkOrderId','CustomerId','VehicleId','WoNumber','Status','CreatedOn']);
 const lines=parseHistoryCsv(lineCsv,['Id','WorkOrderId']);
 const seen=new Set(),seenLines=new Set();
 const stagedOrders=orders.map(o=>{const key=id(o.WorkOrderId);if(seen.has(key))throw Error('Duplicate work order ID');seen.add(key);
  return [key,id(o.CustomerId,true),id(o.VehicleId,true),o.WoNumber,o.Status,o.CreatedOn,JSON.stringify(o)];});
 const stagedLines=lines.map(l=>{const key=id(l.Id),order=id(l.WorkOrderId);if(seenLines.has(key)||!seen.has(order))throw Error('Duplicate or orphan line');seenLines.add(key);return [key,order,JSON.stringify(l)];});
 if(!stagedOrders.length||!stagedLines.length)throw Error('Empty export');
 return {stagedOrders,stagedLines};
}
export function encodeCsv(headers,rows){
 const quoted=v=>'"'+v.replaceAll('"','""')+'"';
 // Unquoted empty string for optional normalized foreign keys only, PostgreSQL NULL.
 return headers.join(',')+'\r\n'+rows.map(r=>r.map(v=>v===''?'':quoted(v)).join(',')).join('\r\n')+'\r\n';
}
if(process.argv[1]?.endsWith('prepare-tracs-history.mjs')){
 try{if(process.argv.length!==6)throw Error('Expected input/output files');
 const {stagedOrders,stagedLines}=mapHistory(readFileSync(process.argv[2],'utf8'),readFileSync(process.argv[3],'utf8'));
 writeFileSync(process.argv[4],encodeCsv(['source_id','customer_source_id','vehicle_source_id','work_order_number','source_status','source_created_on','original_values'],stagedOrders),{mode:0o600,flag:'wx'});
 writeFileSync(process.argv[5],encodeCsv(['source_id','work_order_source_id','original_values'],stagedLines),{mode:0o600,flag:'wx'});
 console.log(JSON.stringify({workOrders:stagedOrders.length,lineItems:stagedLines.length}));
 }catch{console.error('Invalid source header, duplicate/orphan ID, malformed CSV or existing output. Check input and remove any partial manually reviewed output before retrying. No source content printed.');process.exitCode=1;}
}
