import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveWriteShopScope } from './lib/auth.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Api = Hono<{ Bindings: Env; Variables: AppVariables }>;
type Ctx = Context<{ Bindings: Env; Variables: AppVariables }>;
const customerSchema = z.object({ shopId:z.string().trim().min(1), name:z.string().trim().min(1).max(100), expectedRevision:z.number().int().nonnegative() });
const vehicleSchema = z.object({ shopId:z.string().trim().min(1), makeModel:z.string().trim().min(2).max(100), segment:z.enum(['TWO_WHEELER','HATCHBACK','SEDAN','COMPACT_SUV','SUV_7','LUXURY']), fuelType:z.enum(['PETROL','DIESEL','CNG','HYBRID','EV']), transmission:z.enum(['MANUAL','AUTOMATIC']), lastOdometerKm:z.number().int().min(0).max(2_000_000).nullable(), odometerCorrectionReason:z.string().trim().min(5).max(500).optional(), expectedRevision:z.number().int().nonnegative() });

async function replay(c:Ctx,key:string,hash:string,route:string){const r=await findIdempotencyRecord(c.env.DB,key,c.get('actor').id,route);if(!r)return null;if(r.request_hash!==hash)return jsonError(c,409,'IDEMPOTENCY_CONFLICT','This request key was already used with different details.');return new Response(r.response_body,{status:r.response_status,headers:{'content-type':'application/json; charset=UTF-8','x-idempotent-replay':'true'}});}
async function update(c:Ctx,kind:'customer'|'vehicle',id:string){
 const key=c.req.header('idempotency-key')?.trim(); if(!key||key.length>128)return jsonError(c,400,'MISSING_IDEMPOTENCY_KEY','A request key is required.');
 const raw=await c.req.text();let body:unknown;try{body=JSON.parse(raw);}catch{return jsonError(c,400,'VALIDATION_ERROR','Enter valid profile details.');}
 const parsed=(kind==='customer'?customerSchema:vehicleSchema).safeParse(body);if(!parsed.success)return jsonError(c,400,'VALIDATION_ERROR','Profile details are invalid.');
 const data=parsed.data as z.infer<typeof customerSchema> & Partial<z.infer<typeof vehicleSchema>>, actor=c.get('actor'), scope=resolveWriteShopScope(actor,data.shopId);if(!scope.ok)return jsonError(c,403,'BRANCH_FORBIDDEN',scope.message);
 if(actor.role!=='OWNER_ADMIN')return jsonError(c,403,'BRANCH_FORBIDDEN','Only an owner admin can edit shared customer or vehicle identity details.');
 const route=`${c.req.method}:${c.req.path}`,hash=await hashRequestBody(raw), prior=await replay(c,key,hash,route);if(prior)return prior;
 const table=kind==='customer'?'customers':'vehicles', entityType=kind==='customer'?'customer_profile':'vehicle_profile';
 const current=await c.env.DB.prepare(`SELECT id,profile_revision AS revision${kind==='vehicle'?',last_odometer_km AS lastOdometerKm':''} FROM ${table} WHERE id=? AND EXISTS (SELECT 1 FROM job_cards j WHERE j.${kind}_id=${table}.id AND j.shop_id=?)`).bind(id,scope.shopId).first<{id:string;revision:number;lastOdometerKm?:number|null}>();
 if(!current)return jsonError(c,404,'NOT_FOUND',`Profile is not available in this branch.`);
 const expected=data.expectedRevision, token=crypto.randomUUID(), at=new Date().toISOString();
 const vehicleData=data as z.infer<typeof vehicleSchema>;
 const odoChanged=kind==='vehicle' && vehicleData.lastOdometerKm !== current.lastOdometerKm;
 const reason=vehicleData.odometerCorrectionReason?.trim();
 if(odoChanged && (!reason || reason.length<5))return jsonError(c,400,'VALIDATION_ERROR','A reason of at least 5 characters is required to correct the profile odometer.');
 const fields=kind==='customer'?`name=?`:`make_model=?,segment=?,fuel_type=?,transmission=?,last_odometer_km=?`;
 const values=kind==='customer'?[data.name]:[data.makeModel,data.segment,data.fuelType,data.transmission,data.lastOdometerKm];
 const responseBody=JSON.stringify({data:{id,kind,revision:expected+1},meta:{requestId:c.get('requestId')}});
 try {const statements=[
  c.env.DB.prepare(`UPDATE ${table} SET ${fields},profile_revision=profile_revision+1,profile_write_token=? WHERE id=? AND profile_revision=? AND EXISTS (SELECT 1 FROM job_cards j WHERE j.${kind}_id=${table}.id AND j.shop_id=?)`).bind(...values,token,id,expected,scope.shopId),
  ...(odoChanged?[c.env.DB.prepare(`INSERT INTO vehicle_odometer_corrections(id,vehicle_id,shop_id,previous_odometer_km,corrected_odometer_km,reason,recorded_at,recorded_by) SELECT ?,?,?,?,?,?,?,? FROM vehicles WHERE id=? AND profile_write_token=?`).bind(crypto.randomUUID(),id,scope.shopId,current.lastOdometerKm??null,vehicleData.lastOdometerKm,reason,at,actor.id,id,token)]:[]),
  c.env.DB.prepare(`INSERT INTO audit_logs(id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at) SELECT ?,?,?,?,?,?,?,?,? FROM ${table} WHERE id=? AND profile_write_token=?`).bind(crypto.randomUUID(),c.get('requestId'),scope.shopId,actor.id,'UPDATE',entityType,id,JSON.stringify({revision:expected+1}),at,id,token),
  c.env.DB.prepare(`INSERT INTO idempotency_keys(id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at) SELECT ?,?,?,?,?,200,?,?,? FROM ${table} WHERE id=? AND profile_write_token=?`).bind(crypto.randomUUID(),key,actor.id,route,hash,responseBody,at,id,token),
 ];const result=await c.env.DB.batch(statements);if(result[0]?.meta.changes!==1)return (await replay(c,key,hash,route))??jsonError(c,409,'CONFLICT','The profile changed in another update. Reload before saving.');
 return new Response(responseBody,{headers:{'content-type':'application/json; charset=UTF-8'}});
 }catch(e){const p=await replay(c,key,hash,route);if(p)return p;throw e;}
}
export function registerProfileEditRoutes(app:Api){app.post('/api/v1/customers/:id/profile',c=>update(c,'customer',c.req.param('id')));app.post('/api/v1/vehicles/:id/profile',c=>update(c,'vehicle',c.req.param('id')));}
