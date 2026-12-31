import test from 'node:test';
import assert from 'node:assert/strict';
import { locationsRequest, productsRequest, reviewCart, simulateAdd } from './kroger.mjs';
const locationId = '00000001';
const item = {upc:'000000000001',quantity:3};
const review = {locationId,items:[item]};
const evidence = [{locationId,upc:item.upc,available:true}];
const operationId = 'synthetic-operation-001';
function context() {
  const records = new Map();
  let calls = 0;
  return {
    calls:()=>calls, records,
    confirmed:true, session:{kind:'synthetic-authorized-customer',cartLocationId:locationId}, operationId,
    ledger:{
      async claim(id,digest) { if(records.has(id)) return false; records.set(id,{digest}); return true; },
      async finish(id,status) { records.get(id).status=status; }
    },
    mockTransport:async req=>{ calls++; assert.equal(req.url,'https://api.kroger.com/v1/cart/add');assert.equal(req.method,'PUT');assert.deepEqual(req.body,{items:[item]});return {status:204};}
  };
}
test('locations and products requests only contain reviewed store criteria',()=>{
  assert.equal(new URL(locationsRequest('00000').url).searchParams.get('filter.zipCode.near'),'00000');
  const u=new URL(productsRequest(locationId,'rice & beans').url);
  assert.equal(u.searchParams.get('filter.locationId'),locationId);
  assert.equal(u.searchParams.get('filter.term'),'rice & beans');
  assert.throws(()=>productsRequest('', 'beans'));
  assert.throws(()=>productsRequest(locationId,'\n'));
  assert.throws(()=>locationsRequest('00000&foo'));
});
test('strict cart fields and matched store availability',()=>{
  assert.deepEqual(reviewCart(review,evidence),review);
  for(const invalid of [
    {...review,profile:'private'}, {...review,items:[]}, {...review,items:[{...item,grams:50}]},
    {...review,items:[{upc:item.upc}]}, {...review,items:[{...item,quantity:1.5}]},
    {...review,items:[{...item,quantity:0}]}, {...review,items:[item,item]},
    {...review,locationId:'00000002'}
  ]) assert.throws(()=>reviewCart(invalid,evidence));
  for(const results of [[], [{...evidence[0],available:false}], [{...evidence[0],available:null}], [evidence[0],evidence[0]]])
    assert.throws(()=>reviewCart(review,results));
});
test('no mutation without customer authorization, matching cart store and explicit confirmation',async()=>{
  const c=context();
  for(const opt of [{...c,confirmed:false},{...c,session:null},{...c,session:{...c.session,cartLocationId:'00000002'}}]) {
    await assert.rejects(simulateAdd(review,evidence,opt));
  }
  assert.equal(c.calls(),0);
});
test('repeat and concurrent operation IDs cannot add twice',async()=>{
  const c=context();
  const results=await Promise.all([simulateAdd(review,evidence,c),simulateAdd(review,evidence,c)]);
  assert.deepEqual(results.map(x=>x.status).sort(),['already-attempted','simulated-added']);
  assert.equal(c.calls(),1);
});
test('ambiguous timeout refuses automatic duplicate retry',async()=>{
  const c=context();let calls=0;
  c.mockTransport=async()=>{calls++;throw Error('timeout');};
  assert.equal((await simulateAdd(review,evidence,c)).status,'uncertain-check-cart');
  assert.equal((await simulateAdd(review,evidence,c)).status,'already-attempted');
  assert.equal(calls,1);
});
test('non-204 result stays uncertain and cannot be retried automatically',async()=>{
  const c=context();let calls=0;
  c.mockTransport=async()=>{calls++;return {status:429};};
  assert.equal((await simulateAdd(review,evidence,c)).status,'uncertain-check-cart');
  assert.equal((await simulateAdd(review,evidence,c)).status,'already-attempted');
  assert.equal(calls,1);
});
