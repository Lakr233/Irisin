const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
    stripHtmlComments,
    extractSection,
    validatePullBody,
    shouldSkipPull,
    checkPullHygiene,
} = require('./pr-hygiene.cjs');

const VALID_EN_BODY = `
## Summary

Fix a crash when committing a recovery journal during package removal.

## Verification

Ran \`make check\` and \`make harness\` locally.

## AI assistance

Claude Code, Claude Opus

## Self Agent Review Report

### Stage 1: Requirement

Fixes a reproducible race during transaction finalization; minimal scope with no new public API.

### Stage 2: Implementation approach

Flushes the recovery journal before removing the staged directory while preserving existing daemon and IrisinKit boundaries.

### Stage 3: Code & Verification

Reviewed full merge-base diff: checked error propagation, cleanup paths, and added a unit test covering interrupted removal.
`;

const VALID_ZH_BODY = `
## Summary

修复仓库索引刷新时的版本比较边界问题。

## AI 辅助

Claude Code, Claude Opus

## Self Agent Review Report

### Stage 1: 需求合理性

修复已复现的带 epoch 版本号排序错误，无新增多余配置项。

### Stage 2: 实现方向

复用既有版本解析入口处理 epoch 与修订号比较，保持与 APT 规范一致。

### Stage 3: 代码实现

已通读完整 diff，核查空字符串与非法版本号分支，补齐单测并跑通 \`make harness\`。
`;

test('valid English PR body with all three staged self-review sections passes', () => {
    const res = validatePullBody(VALID_EN_BODY);
    assert.equal(res.ok, true);
    assert.deepEqual(res.errors, []);
});

test('valid Chinese PR body passes', () => {
    const res = validatePullBody(VALID_ZH_BODY);
    assert.equal(res.ok, true);
    assert.deepEqual(res.errors, []);
});

test('compact inline bullet stage format inside Self Agent Review Report passes', () => {
    const body = `
## AI assistance
None

## Self Agent Review Report
- **Stage 1 (Requirement):** Fixes a concrete crash on empty input with minimal diff.
- **Stage 2 (Approach):** Handles empty slices at the existing boundary without changing wire format.
- **Stage 3 (Code):** Audited merge-base diff, verified bounds checks, and ran unit tests cleanly.
`;
    const res = validatePullBody(body);
    assert.equal(res.ok, true);
});

test('rejects missing Self Agent Review Report section', () => {
    const body = `
## Summary
Some fix.

## AI assistance
None
`;
    const res = validatePullBody(body);
    assert.equal(res.ok, false);
    assert.ok(res.errors.some(err => err.includes('Self Agent Review Report')));
});

test('rejects unfilled template where only HTML comments remain', () => {
    const templateLike = `
## AI assistance
<!-- Harness and model -->

## Self Agent Review Report
### Stage 1: Requirement
<!-- Why this change is needed -->
### Stage 2: Implementation approach
<!-- Approach notes -->
### Stage 3: Code & Verification
<!-- Code review notes -->
`;
    const res = validatePullBody(templateLike);
    assert.equal(res.ok, false);
    assert.equal(res.errors.length, 4);
});

test('rejects placeholder-only or overly terse stage entries', () => {
    const body = `
## AI assistance
None

## Self Agent Review Report

### Stage 1: Requirement
TBD

### Stage 2: Implementation approach
LGTM

### Stage 3: Code & Verification
looks good
`;
    const res = validatePullBody(body);
    assert.equal(res.ok, false);
    assert.equal(res.errors.length, 3);
});

test('rejects missing Stage 2 when Stage 1 and Stage 3 are present', () => {
    const body = `
## AI assistance
Claude Code, Claude Opus

## Self Agent Review Report

### Stage 1: Requirement
Fixes an off-by-one bug in dpkg status stanza serialization when the trailing newline is absent.

### Stage 3: Code & Verification
Checked all error paths, temp-file cleanup, and ran AptRepository host tests.
`;
    const res = validatePullBody(body);
    assert.equal(res.ok, false);
    assert.ok(res.errors.some(err => err.includes('Stage 2')));
});

test('ignores headings inside fenced code blocks when extracting sections', () => {
    const body = `
## Summary
Example:
\`\`\`markdown
## Self Agent Review Report
### Stage 1: Requirement
Fake text inside a code block that must not satisfy the real check.
### Stage 2: Implementation approach
Fake text inside a code block that must not satisfy the real check.
### Stage 3: Code & Verification
Fake text inside a code block that must not satisfy the real check.
\`\`\`

## AI assistance
None
`;
    const res = validatePullBody(body);
    assert.equal(res.ok, false);
    assert.ok(res.errors.some(err => err.includes('Missing `## Self Agent Review Report`')));
});

test('stripHtmlComments removes multiline comments cleanly', () => {
    assert.equal(stripHtmlComments('a<!-- hidden\nblock -->b').trim(), 'ab');
    assert.equal(extractSection('## AI assistance\n<!-- comment -->\nNone\n', /^##\s+AI assistance$/i), 'None');
});

test('shouldSkipPull exempts bots and bot-skip label only', () => {
    assert.ok(shouldSkipPull({ user: { type: 'Bot', login: 'dependabot[bot]' }, labels: [] }));
    assert.ok(shouldSkipPull({ user: { type: 'User', login: 'dev' }, labels: [{ name: 'bot-skip' }] }));
    assert.equal(shouldSkipPull({ user: { type: 'User', login: 'dev' }, labels: [] }), null);
});

test('checkPullHygiene fails core when PR body lacks Self Agent Review Report and succeeds when valid', async () => {
    const makeCore = () => {
        const errors = [];
        let failed = null;
        return {
            errors,
            get failed() { return failed; },
            info() {},
            error(msg) { errors.push(msg); },
            setFailed(msg) { failed = msg; },
        };
    };

    const failCore = makeCore();
    const failRes = await checkPullHygiene({
        github: {
            rest: {
                pulls: {
                    async get() {
                        return { data: { number: 42, body: 'No template used', user: { login: 'alice' }, labels: [] } };
                    },
                },
            },
        },
        context: { repo: { owner: 'Lakr233', repo: 'Irisin' }, payload: { pull_request: { number: 42 } } },
        core: failCore,
    });
    assert.equal(failRes.ok, false);
    assert.ok(failCore.failed);
    assert.ok(failCore.errors.length >= 2);

    const passCore = makeCore();
    const passRes = await checkPullHygiene({
        github: {
            rest: {
                pulls: {
                    async get() {
                        return { data: { number: 43, body: VALID_EN_BODY, user: { login: 'alice' }, labels: [] } };
                    },
                },
            },
        },
        context: { repo: { owner: 'Lakr233', repo: 'Irisin' }, payload: { pull_request: { number: 43 } } },
        core: passCore,
    });
    assert.equal(passRes.ok, true);
    assert.equal(passCore.failed, null);
});
