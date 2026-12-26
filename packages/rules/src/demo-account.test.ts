import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { demoAccountMessages, demoAccountRefusal } from './demo-account.js';

describe('shared demo account', () => {
    it('recognizes its own refusals and no other', () => {
        for (const message of Object.values(demoAccountMessages)) {
            assert.equal(demoAccountRefusal(message), message);
        }

        assert.equal(demoAccountRefusal('El evento es de otro organizador.'), undefined);
        assert.equal(demoAccountRefusal(undefined), undefined);
    });
});
