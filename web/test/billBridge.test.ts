import assert from 'node:assert/strict';
import test from 'node:test';
import { billDue, bridgeRoot, planBillUpdates, readBillBridge, saveBillBridge } from '../src/billBridge.ts';
import { accountBody, accountFields, billPeriodOf, lastMonthText, noteFromFields } from '../src/library.ts';

const power = () => noteFromFields('P', 'Accounts/Power.md', accountBody({
  name: 'Power', provider: 'Progress Energy', account: '123456', signin: 'https://example.com', autopay: true, bill: '142.18',
}), 1, false);

test('bill settings stay in this browser and only accept an https bridge', () => {
  const bag = new Map<string, string>();
  const jar = { getItem: (key: string) => bag.get(key) ?? null, setItem: (key: string, value: string) => { bag.set(key, value); } };
  saveBillBridge({ url: ' https://bills.example.com/ ', token: ' read-token-with-thirty-two-chars!! ', syncedAt: 5 }, jar);
  assert.deepEqual(readBillBridge(jar), { url: 'https://bills.example.com/', token: 'read-token-with-thirty-two-chars!!', syncedAt: 5 });
  assert.equal(bridgeRoot('https://bills.example.com/mcp/'), 'https://bills.example.com/mcp');
  assert.equal(bridgeRoot('http://bills.example.com'), undefined);
  assert.equal(bridgeRoot('https://user:secret@bills.example.com'), undefined);
  assert.equal(billDue(86_400_000, 0), true);
  assert.equal(billDue(1_000, 0), false);
});

test('a newer bill updates the tile and leaves the typed provider in place', () => {
  const note = power();
  const [change] = planBillUpdates([note], 'Accounts', [{
    category: 'power', period: '2026-11', amount: '88.10', provider: 'Someone Else', quality: 'observed', source: 'bank_transaction',
  }]);
  assert.equal(change.id, 'P');
  assert.equal(lastMonthText(change.body), '88.10 · 2026-11');
  const fields = accountFields('Power', change.body);
  assert.equal(fields.provider, 'Progress Energy');
  assert.equal(fields.account, '123456');
  const kept = accountBody(fields, change.body);
  assert.equal(billPeriodOf(kept), '2026-11');

  const again = planBillUpdates([{ ...note, body: change.body }], 'Accounts', [{
    category: 'power', period: '2026-10', amount: '1.00', provider: '', quality: 'observed', source: 'bank_transaction',
  }]);
  assert.deepEqual(again, []);

  const gas = planBillUpdates([], 'Accounts', [{
    category: 'gas', period: '2026-11', amount: '40', provider: 'City Gas', quality: 'estimate', source: 'manual',
  }]);
  assert.equal(gas[0].path, 'Accounts/Natural Gas.md');
  assert.equal(accountFields('Natural Gas', gas[0].body).provider, 'City Gas');
});
