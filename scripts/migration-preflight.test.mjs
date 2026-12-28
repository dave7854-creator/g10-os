import test from 'node:test';
import assert from 'node:assert/strict';
import {validateMigration} from './migration-preflight.mjs';

const sample = {
  customers:[{sourceId:1}],
  vehicles:[{sourceId:2,customerSourceId:1}],
  workOrders:[{sourceId:3,customerSourceId:1,vehicleSourceId:2,status:'partially_paid'}],
  lineItems:[{sourceId:4,workOrderSourceId:3}],
  impounds:[{sourceId:'T1',status:'active_impound',towDate:'2026-12-27',vin:'SYNTHETIC'}],
  fees:[{sourceId:'F1',impoundSourceId:'T1',amount:50}],
  payments:[],
};
for(const [name,input,ok] of [
  ['valid export including partially paid',sample,true],
  ['duplicate ID',{...sample,customers:[...sample.customers,...sample.customers]},false],
  ['orphan line',{...sample,lineItems:[{sourceId:4,workOrderSourceId:999}]},false],
  ['outside active-only scope',{...sample,impounds:[{...sample.impounds[0],status:'released'}]},false],
  ['invalid amount',{...sample,fees:[{sourceId:'F1',impoundSourceId:'T1',amount:'bad'}]},false],
  ['missing source array',{...sample,vehicles:null},false],
]) test(name,()=>assert.equal(validateMigration(input).ok,ok));
