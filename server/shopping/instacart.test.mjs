import test from 'node:test';
import assert from 'node:assert/strict';
import { buildDevelopmentList, createDevelopmentList } from './instacart.mjs';
const item = { name: 'Canned beans', amount: { quantity: 2, unit: 'package' } };
const review = (...items) => ({ version: 1, source: 'sample', items });
const options = { confirmed: true, apiKey: 'synthetic-test-only' };
test('only the reviewed name, count and unit enter the request', () => {
  assert.deepEqual(buildDevelopmentList(review(item)), {
    title:'NutriPlanr sample shopping list', link_type:'shopping_list', expires_in:1,
    line_items:[{name:'Canned beans', quantity:2, unit:'package'}]
  });
});
test('no implicit one each, bad counts, prep mass, tags or extra fields', () => {
  for (const input of [
    review(), review({name:'Rice'}), review({...item, amount:null}), review({...item, prepGrams:275}),
    review({...item, amount:{quantity:2,unit:'g'}}), review({...item, amount:{quantity:0,unit:'each'}}),
    review({...item, amount:{quantity:2.5,unit:'each'}}), review({...item, name:'A\nB'}),
    review(item,{...item,name:'canned   beans'}), {...review(item), profileID:'private'},
    {...review(item),source:'production'}, review(...Array(101).fill(item))
  ]) assert.throws(() => buildDevelopmentList(input));
});
test('refuses without confirmation, key or valid count before transport', async () => {
  let calls=0; const transport=async()=>{calls++;throw Error('unexpected')};
  for (const [draft, opt] of [[review(item),{...options,confirmed:false}], [review(item),{...options,apiKey:''}],
      [review({name:'Rice'}),options]]) {
    await assert.rejects(createDevelopmentList(draft,{...opt,transport}));
  }
  assert.equal(calls,0);
});
test('one approved POST to the fixed development host returns only the marketplace page', async () => {
  let calls=0; const link='https://www.instacart.com/store/shopping_lists/test';
  const transport=async(url,init)=>{
    calls++; assert.equal(url,'https://connect.dev.instacart.tools/idp/v1/products/products_link');
    assert.equal(init.method,'POST');assert.equal(init.redirect,'error');
    assert.equal(init.headers.Authorization,'Bearer synthetic-test-only');
    assert.deepEqual(JSON.parse(init.body),buildDevelopmentList(review(item)));
    return {ok:true,json:async()=>({products_link_url:link})};
  };
  assert.equal(await createDevelopmentList(review(item),{...options,transport}),link);assert.equal(calls,1);
});
test('provider errors and malformed destinations never return a success link',async()=>{
  for (const response of [{ok:false}, ...['http://www.instacart.com','https://wrong.example','https://www.instacart.com@wrong.example','https://user@www.instacart.com','not a URL',null].map(link=>({ok:true,json:async()=>({products_link_url:link})}))]) {
    await assert.rejects(createDevelopmentList(review(item),{...options,transport:async()=>response}));
  }
});

// Recipe input must pass the same explicit-count and allowlist gates. No
// source permalink, folder, recipe title, notes or preparation amounts belong
// in the provider payload.
test('reviewed recipe names and counts use the same development adapter', async () => {
  const recipe = { ...review(item), source: 'recipe' };
  let calls = 0;
  const transport = async (_url, init) => {
    calls++;
    assert.deepEqual(JSON.parse(init.body), {
      title:'NutriPlanr shopping list', link_type:'shopping_list', expires_in:1,
      line_items:[{name:'Canned beans',quantity:2,unit:'package'}]
    });
    return {ok:true,json:async()=>({products_link_url:'https://www.instacart.com/store/shopping_lists/test'})};
  };
  for (const unknown of [
    {...recipe, sourceURL:'https://example.invalid/private'},
    {...recipe, folder:'private fixture'},
    {...recipe, items:[{name:'Rice'}]},
    {...recipe, items:[{...item,recipeGrams:275}]},
    {...recipe, items:[{...item,amount:{quantity:2,unit:'cup'}}]}
  ]) await assert.rejects(createDevelopmentList(unknown,{...options,transport}));
  assert.equal(calls,0);
  await createDevelopmentList(recipe,{...options,transport});
  assert.equal(calls,1);
});
