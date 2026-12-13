export function parseTaskId(value) {
    const id = String(value ?? '');
    return /^[1-9][0-9]{0,18}$/.test(id) ? id : null;
}

export function taskNotificationLink(notification) {
    if (notification?.notification_type === 'chat_message') return null;
    const id = parseTaskId(notification?.related_task ?? notification?.task_id);
    return id ? `/tasks?task=${id}` : null;
}

export function taskLoginLink(location) {
    const id = ['/tasks', '/login'].includes(location.pathname)
        ? parseTaskId(new URLSearchParams(location.search).get('task'))
        : null;
    return id ? `/login?task=${id}` : '/login';
}
