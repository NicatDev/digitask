import React, { useState } from 'react';
import { Tabs, Typography } from 'antd';
import { useSearchParams } from 'react-router-dom';
import TaskTab from './components/TaskTab';
import CustomerTab from './components/CustomerTab';
import CustomerImportTab from './components/CustomerImportTab';
import { useAuth } from '../../context/AuthContext';
import { parseTaskId } from '../../utils/taskNotificationLink';

import styles from './style.module.scss';

const { Title } = Typography;

const Tasks = () => {
    const [selectedTab, setSelectedTab] = useState('1');
    const [searchParams, setSearchParams] = useSearchParams();
    const linkedTaskId = parseTaskId(searchParams.get('task'));
    const activeTab = linkedTaskId ? '1' : selectedTab;
    const { user } = useAuth();
    const canSeeCustomerDataTools = Boolean(user?.is_admin || user?.is_super_admin);

    const items = [
        {
            key: '1',
            label: 'Tapşırıqlar',
            children: <TaskTab isActive={activeTab === '1'} linkedTaskId={linkedTaskId} />,
        },
        {
            key: '2',
            label: 'Müştərilər',
            children: <CustomerTab isActive={activeTab === '2'} />,
        },
        ...(canSeeCustomerDataTools
            ? [
                {
                    key: '3',
                    label: 'Managing customer datas',
                    children: <CustomerImportTab />,
                },
            ]
            : []),
    ];

    const onChange = (key) => {
        setSelectedTab(key);
        if (linkedTaskId) {
            const nextParams = new URLSearchParams(searchParams);
            nextParams.delete('task');
            setSearchParams(nextParams, { replace: true });
        }
    };

    return (
        <div className={styles.tasksPage}>
            <Title level={2}>Tapşırıq İdarəetməsi</Title>
            <Tabs activeKey={activeTab} items={items} onChange={onChange} />
        </div>
    );
};

export default Tasks;
