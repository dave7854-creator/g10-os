export type AmountLine={type:string;qty:string;rate:string;source_id?:string;original_qty?:string;original_rate?:string;original_total?:string};
const numeric=(value:unknown):number|null=>typeof value==='string'&&value.trim()!==''&&Number.isFinite(Number(value))?Number(value):null;
const roundCents=(n:number)=>Math.sign(n)*Math.round(Math.abs(n)*100+1e-8);
export function lineAmountCents(line:AmountLine):number|null{
 const qty=numeric(line.qty),rate=numeric(line.rate);
 if(qty===null||rate===null||!Number.isFinite(qty*rate))return null;
 const originalQty=numeric(line.original_qty),originalRate=numeric(line.original_rate),originalTotal=numeric(line.original_total);
 if(line.source_id&&originalQty!==null&&originalRate!==null&&originalTotal!==null&&qty===originalQty&&rate===originalRate)return roundCents(originalTotal);
 return roundCents(qty*rate);
}
export function repairAmounts(lines:AmountLine[],shopPercent:string){
 let labor=0,parts=0,other=0,invalidLines=0;
 for(const line of lines){
  const amount=lineAmountCents(line);
  if(amount===null){invalidLines++;continue;}
  if(line.type==='Labor')labor+=amount;
  else if(['Part','Tire','Wheel'].includes(line.type))parts+=amount;
  else if(['Item','Charge','Note','Job'].includes(line.type))other+=amount;
  else invalidLines++;
 }
 const percent=shopPercent.trim()===''?0:numeric(shopPercent);
 const invalidPercent=percent===null||percent<0||percent>100;
 const supplies=invalidPercent?0:roundCents(labor/100*percent/100);
 return {labor,parts,other,items:labor+parts+other,supplies,total:labor+parts+other+supplies,invalidLines,invalidPercent,incomplete:invalidLines>0||invalidPercent};
}
