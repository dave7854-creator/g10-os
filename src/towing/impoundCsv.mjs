export const IMPOUND_COLUMNS = ['Call #','Stock #','Invoice #','Account','Vehicle','Plate','VIN','Impound Date','Days Held','Total','Balance Due','Storage Lot','','Tasks'];
export function encodeImpoundCsv(rows, safe=false){
  const quote=v=>'"'+(safe&&/^[\s]*[=+@-]/.test(v)?"'"+v:v).replaceAll('"','""')+'"';
  return [IMPOUND_COLUMNS,...rows].map(row=>row.map(quote).join(',')).join('\r\n')+'\r\n';
}
export function parseImpoundCsv(input){
  const text=input.replace(/^\uFEFF/,''); const records=[]; let row=[],field='',quoted=false,closed=false;
  function endField(){row.push(field);field='';closed=false;}
  function endRow(){endField();records.push(row);row=[];}
  for (let i=0;i<text.length;i++){
    let c=text[i];
    if(quoted){ if(c==='"'){if(text[i+1]==='"'){field+='"';i++;}else{quoted=false;closed=true;}}else field+=c;continue;}
    if(c==='"'&&!field&&!closed){quoted=true;continue;}
    if(c===','){endField();continue;}
    if(c==='\r'||c==='\n'){if(c==='\r'&&text[i+1]==='\n')i++;endRow();continue;}
    if(closed||c==='"')throw new Error('Malformed CSV quotation');
    field+=c;
  }
  if(quoted)throw new Error('Unclosed CSV quotation');
  if(field||row.length||closed)endRow();
  const header=records.shift()??[];
  if(header.length!==14||header.some((v,i)=>v!==IMPOUND_COLUMNS[i]))throw new Error('Source header mismatch');
  const seen=new Set();
  return records.map(row=>{
    if(row.length!==14||!row[0].trim()||seen.has(row[0]))throw new Error('Missing or duplicate call number or column count mismatch');
    seen.add(row[0]);return row;
  });
}
