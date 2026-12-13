import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';
import { taskLoginLink, taskNotificationLink } from '../src/utils/taskNotificationLink.js';

test('Task links survive login and reject unrelated or invalid destinations', () => {
    const path = taskNotificationLink({ related_task: 42, notification_type: 'survey_saved' });
    assert.equal(path, '/tasks?task=42');
    assert.equal(taskLoginLink(new URL(path, 'https://digitask.test')), '/login?task=42');
    assert.equal(taskLoginLink(new URL('https://digitask.test/login?task=42')), '/login?task=42');
    assert.equal(taskNotificationLink({ task_id: 42, notification_type: 'chat_message' }), null);
    assert.equal(taskLoginLink(new URL('https://digitask.test/tasks?task=//other.test')), '/login');
    assert.equal(taskLoginLink(new URL('https://digitask.test/users?task=42')), '/login');
});

test('System task notifications focus a matching tab or open a task URL', async () => {
    const origin = 'https://digitask.test';
    const actions = [];
    const listeners = {};
    let windows = [];
    let onBackgroundMessage;
    const script = readFileSync(new URL('../public/firebase-messaging-sw.js', import.meta.url), 'utf8');

    runInNewContext(script, {
        URL,
        importScripts: () => assert.ok(listeners.notificationclick),
        firebase: {
            initializeApp() {},
            messaging: () => ({ onBackgroundMessage: (callback) => { onBackgroundMessage = callback; } }),
        },
        self: {
            location: { origin },
            addEventListener: (name, callback) => { listeners[name] = callback; },
            clients: {
                matchAll: async () => windows,
                openWindow: async (url) => actions.push(url),
            },
            registration: {
                showNotification: async (title) => actions.push(title),
            },
        },
    });

    const click = async (data) => {
        let work;
        listeners.notificationclick({
            notification: { data, close: () => actions.push('close') },
            waitUntil: (promise) => { work = promise; },
            stopImmediatePropagation: () => actions.push('handled'),
        });
        await work;
    };

    const task = { type: 'notification', task_id: '42' };
    const url = `${origin}/tasks?task=42`;
    await click({ FCM_MSG: { data: task } });
    assert.deepEqual(actions.splice(0), ['handled', 'close', url]);

    windows = [{ url, focus: async () => actions.push('focus') }];
    await click(task);
    assert.deepEqual(actions.splice(0), ['handled', 'close', 'focus']);

    await click({ ...task, notification_type: 'chat_message' });
    await onBackgroundMessage({ data: task, notification: { title: 'Auto-displayed' } });
    assert.deepEqual(actions, []);
    await onBackgroundMessage({ data: task });
    assert.deepEqual(actions, ['Digitask']);
});
