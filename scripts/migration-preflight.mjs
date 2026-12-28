// Read-only preflight for normalized TRACS/Towbook exports. No network or database.
export function validateMigration(data) {
  const errors = {}, warnings = {}, counts = {};
  const bump = (obj, key) => obj[key] = (obj[key] || 0) + 1;
  const keys = {};
  const groups = ['customers','vehicles','workOrders','lineItems','impounds','owners','lienHolders','fees','payments','notices'];
  const required = ['customers','vehicles','workOrders','lineItems','impounds'];
  const id = x => typeof x === 'string' ? x.trim() : Number.isSafeInteger(x) ? String(x) : '';
  for (const group of groups) {
    const rows = data[group];
    if (!Array.isArray(rows)) {
      if (required.includes(group)) bump(errors, group+'.missingArray');
      counts[group] = 0; keys[group] = new Map(); continue;
    }
    counts[group] = rows.length; keys[group] = new Map();
    for (const row of rows) {
      if (!row || typeof row !== 'object' || Array.isArray(row)) { bump(errors,group+'.invalidRow'); continue; }
      const key = id(row.sourceId);
      if (!key) bump(errors,group+'.missingSourceId');
      else if (keys[group].has(key)) bump(errors,group+'.duplicateSourceId');
      else keys[group].set(key,row);
    }
  }
  const relation = (group, field, target, optional=false) => {
    for (const row of keys[group].values()) {
      const key=id(row[field]);
      if (!key && optional) { bump(warnings,group+'.missingOptional.'+field); continue; }
      if (!key || !keys[target].has(key)) bump(errors,group+'.unresolved.'+field);
    }
  };
  relation('vehicles','customerSourceId','customers',true);
  relation('workOrders','customerSourceId','customers');
  relation('workOrders','vehicleSourceId','vehicles',true);
  relation('lineItems','workOrderSourceId','workOrders');
  for (const group of ['owners','lienHolders','fees','payments','notices']) relation(group,'impoundSourceId','impounds');
  const active = [...keys.impounds.values()].filter(x=>x.status==='active_impound');
  for (const row of keys.impounds.values()) {
    if (row.status !== 'active_impound') bump(errors,'impounds.outsideCurrentScope');
    if (!row.towDate || Number.isNaN(Date.parse(row.towDate))) bump(errors,'impounds.invalidTowDate');
    if (!id(row.vin) && !id(row.plate)) bump(warnings,'impounds.missingVinAndPlate');
  }
  const statuses = new Set(['estimate','approved','in_progress','waiting_parts','completed','invoiced','partially_paid','paid','cancelled']);
  for (const row of keys.workOrders.values()) {
    if (!statuses.has(row.status)) bump(errors,'workOrders.unmappedStatus');
    const vehicle = keys.vehicles.get(id(row.vehicleSourceId));
    if (vehicle && id(vehicle.customerSourceId) && id(vehicle.customerSourceId)!==id(row.customerSourceId)) bump(warnings,'workOrders.vehicleOwnerMismatchReview');
  }
  for (const group of ['fees','payments']) for (const row of keys[group].values()) {
    if (typeof row.amount !== 'number' || !Number.isFinite(row.amount)) bump(errors,group+'.invalidAmount');
    else if (row.amount < 0) bump(warnings,group+'.negativeAmountReview');
  }
  return {ok:Object.keys(errors).length===0,counts,activeImpounds:active.length,errors,warnings};
}

if (typeof process !== 'undefined' && process.argv[1]?.endsWith('migration-preflight.mjs')) {
  const {readFileSync}=await import('node:fs');
  if(process.argv.length!==3){console.error('Usage: node scripts/migration-preflight.mjs normalized.json'); process.exitCode=2;}
  else {try {const result=validateMigration(JSON.parse(readFileSync(process.argv[2],'utf8'))); console.log(JSON.stringify(result,null,2)); if(!result.ok)process.exitCode=1;}catch{console.error('Invalid or inaccessible migration input.');process.exitCode=2;}}
}
