const fs = require('fs');
const path = require('path');
const assert = require('assert');
const source = fs.readFileSync(path.join(__dirname, '../package/contents/ui/main.qml'), 'utf8');
const i18n = x => x;
for (const name of ['isoToUnix', 'antigravityUsageFromResponse']) {
    const start = source.indexOf('    function ' + name + '(');
    eval(source.slice(start, source.indexOf('\n    }', start) + 6));
}
const summary = {groups: [
    {displayName: 'Gemini Models', buckets: [
        {window: 'weekly', remainingFraction: 0, resetTime: '2026-12-12T22:09:28Z'},
        {window: '5h', remainingFraction: 0.82614285, disabled: true}
    ]},
    {displayName: 'Claude and GPT models', buckets: [
        {window: 'weekly', remainingFraction: 1},
        {window: '5h', remainingFraction: 1}
    ]}
]};
const result = antigravityUsageFromResponse({quotaSummary: summary});
assert.equal(result.primary_used_percent, 100);
assert.equal(result.quota_groups.length, 2);
assert.deepEqual(result.quota_groups.map(g => g.buckets.map(b => b.remaining_percent)), [[0, 83], [100, 100]]);
assert.equal(result.quota_groups[0].buckets[1].disabled, true);
assert.equal(result.extra_limits, undefined);
assert(result.primary_resets_at > 0);
// An inactive bucket must not drive the panel gauge or limit warning.
summary.groups[0].buckets[0].remainingFraction = 1;
summary.groups[0].buckets[1].remainingFraction = 0;
const inactive = antigravityUsageFromResponse({quotaSummary: summary});
assert.equal(inactive.primary_used_percent, 0);
assert.equal(inactive.rate_limit_reached, null);
// Primary gauge source selection filters which group drives the gauge while keeping all groups in the popup.
const mixed = {groups: [
    {displayName: 'Gemini Models', buckets: [
        {window: 'weekly', remainingFraction: 0.75},
        {window: '5h', remainingFraction: 0.6}
    ]},
    {displayName: 'Claude and GPT models', buckets: [
        {window: 'weekly', remainingFraction: 0},
        {window: '5h', remainingFraction: 0.9, disabled: true}
    ]}
]};
assert.equal(antigravityUsageFromResponse({quotaSummary: mixed}, 0).primary_used_percent, 100);
assert.equal(antigravityUsageFromResponse({quotaSummary: mixed}, 0).rate_limit_reached, 'rate_limit_reached');
const geminiOnly = antigravityUsageFromResponse({quotaSummary: mixed}, 1);
assert.equal(geminiOnly.primary_used_percent, 40);
assert.equal(geminiOnly.primary_label, '5h limit');
assert.equal(geminiOnly.rate_limit_reached, null);
assert.equal(geminiOnly.quota_groups.length, 2);
const claudeGptOnly = antigravityUsageFromResponse({quotaSummary: mixed}, 2);
assert.equal(claudeGptOnly.primary_used_percent, 100);
assert.equal(claudeGptOnly.rate_limit_reached, 'rate_limit_reached');
assert.equal(claudeGptOnly.quota_groups.length, 2);
// Falls back to all groups if the selected group is absent.
const fallbackOnly = antigravityUsageFromResponse({quotaSummary: {groups: [mixed.groups[0]]}}, 2);
assert.equal(fallbackOnly.primary_used_percent, 40);
assert.throws(() => antigravityUsageFromResponse({quotaSummary: {groups: []}}));
if (process.argv[2]) {
    const raw = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
    const live = antigravityUsageFromResponse(raw.quotaSummary ? raw : {quotaSummary: raw.response});
    assert.equal(live.quota_groups.length, 2);
    assert.equal(live.quota_groups.reduce((n, g) => n + g.buckets.length, 0), 4);
    console.log('Live response: two quota groups, four buckets parsed');
}
console.log('Grouped quota parser checks passed');

function withCredit(amount, type = 'GOOGLE_ONE_AI') {
    return antigravityUsageFromResponse({quotaSummary: summary, userStatus: {userTier: {
        name: 'Pro', availableCredits: [{creditType: type, creditAmount: amount}]
    }}});
}
assert.equal(withCredit('2479').credits_balance, 2479);
assert.equal(withCredit('0').credits_balance, 0);
for (const missing of [undefined, null, '', 'bad', '-1']) {
    assert.equal(withCredit(missing).credits_balance, null);
}
assert.equal(withCredit('500', 'LEGACY_PROMPT').credits_balance, null);
const view = fs.readFileSync(path.join(__dirname, '../package/contents/ui/ProviderView.qml'), 'utf8');
const fmtStart = view.indexOf('    function fmtCredits(');
eval(view.slice(fmtStart, view.indexOf('\n    }', fmtStart) + 6));
const provider = {key: 'antigravity'};
const plasmoid = {configuration: {antigravityCreditRate: 0, creditRate: 0.04, currencySymbol: '€'}};
assert.equal(fmtCredits(0), '0');
assert.equal(fmtCredits(2479), '2479');
// Supply translation substitution for the formatted money output.
const converted = (function() {
    const i18n = (s, ...values) => s.replace(/%([1-9])/g, (_, n) => values[n - 1]);
    eval(view.slice(fmtStart, view.indexOf('\n    }', fmtStart) + 6));
    plasmoid.configuration.antigravityCreditRate = 0.02;
    assert.equal(fmtCredits(100), '100  (~€2.0)');
    provider.key = 'codex';
    assert.equal(fmtCredits(100), '100  (~€4.0)');
})();
console.log('AI credit parsing and independent currency conversion checks passed');
