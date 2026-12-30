import { lazy, Suspense, useState, useEffect, useCallback, useRef } from 'react';
import { BottomNav } from '@/components/BottomNav';
import { DeviceAccess } from '@/components/DeviceAccess';
import { pairedDevice, pairKey, lockKey } from '@/operations/pinVault';
import type { AppEmployee } from '@/components/AppLock';
import { HomeScreen } from '@/screens/HomeScreen';
import { PartsModule } from '@/screens/PartsModule';
import { InquiriesScreen } from '@/screens/InquiriesScreen';
import { ClockInScreen } from '@/screens/ClockInScreen';
import { TimesheetScreen } from '@/screens/TimesheetScreen';
import { SettingsScreen } from '@/screens/SettingsScreen';
import { TowingScreen } from '@/towing/TowingScreen';
import { OperationsScreen } from '@/operations/OperationsScreen';
import { bindOperationsEmployee, endPinSession, usingDevicePin, pauseOperationsSession } from '@/operations/operationsClient';
import { CustomerAccountsScreen } from '@/screens/CustomerAccountsScreen';
import { MessageCenter } from '@/messaging/MessageCenter';
import { useVehicleStore } from '@/vehicleStore';
import type { Screen } from '@/types';
import {
  restoreSession, touchActivity, clearSession, isSessionExpired,
  getSessionTimeout, type AppSession,
} from '@/auth/sessionService';
import { supabase } from '@/supabaseClient';

// The separate Shop management editor isn't needed for login or TRACS.
const ShopScreen = lazy(() => import('@/screens/ShopScreen').then(module => ({ default: module.ShopScreen })));

function App() {
  const [screen, setScreen] = useState<Screen>(() => {
    const route = new URLSearchParams(window.location.search).get('screen');
    return route === 'operations' || route === 'work-orders' ? route : 'home';
  });
  const [employee, setEmployee] = useState<AppEmployee | null>(null);
  const [restoring, setRestoring] = useState(true);
  const [autoLocked, setAutoLocked] = useState(false);
  const store = useVehicleStore();
  const [inquiryVersion, setInquiryVersion] = useState(0);
  const bumpInquiries = () => setInquiryVersion((v) => v + 1);
  const sessionRef = useRef<AppSession | null>(null);

  // Keep direct links separate. A normal shop unlock stays on the dashboard.
  useEffect(() => {
    const url = new URL(window.location.href);
    const route = url.searchParams.get('screen');
    if (screen === 'operations' || screen === 'work-orders') url.searchParams.set('screen', screen);
    else if (route === 'operations' || route === 'work-orders') url.searchParams.delete('screen');
    if (url.href !== window.location.href) window.history.replaceState(null, '', url.href);
  }, [screen]);

  // The old shop session is never a credential for a paired browser.
  useEffect(() => {
    const lock = (notify: boolean) => {
      endPinSession(notify);
      pauseOperationsSession();
      clearSession();
      setEmployee(null);
    };
    const changed = (e: StorageEvent) => {
      if (e.key === lockKey || e.key === pairKey || e.key === null) lock(false);
    };
    const leaving = () => { if (usingDevicePin()) lock(false); };
    const resumed = () => {
      if (employee && usingDevicePin() && !restoreSession()) lock(true);
    };
    window.addEventListener('storage', changed);
    window.addEventListener('pagehide', leaving);
    window.addEventListener('focus', resumed);
    document.addEventListener('visibilitychange', resumed);
    return () => {
      window.removeEventListener('storage', changed);
      window.removeEventListener('pagehide', leaving);
      window.removeEventListener('focus', resumed);
      document.removeEventListener('visibilitychange', resumed);
    };
  }, [employee]);

  // Restore session on mount
  useEffect(() => {
    if (pairedDevice() || new URLSearchParams(location.search).get('setup') === 'pin') {
      clearSession();
      setRestoring(false);
      return;
    }
    const session = restoreSession();
    if (session?.user.source === 'employees') {
      sessionRef.current = session;
      (async () => {
        const { data } = await supabase
          .from('employees')
          .select('id,name,role,active,created_at')
          .eq('id', session.user.id)
          .eq('active', true)
          .maybeSingle();
        if (data) {
          bindOperationsEmployee(data.id);
          setEmployee({ ...data, pin_code: '' });
        } else {
          clearSession();
        }
        setRestoring(false);
      })();
    } else {
      setRestoring(false);
    }
  }, []);

  // Activity tracking — touch session on user interaction
  useEffect(() => {
    if (!employee) return;
    const handler = () => {
      touchActivity();
    };
    window.addEventListener('click', handler);
    window.addEventListener('keydown', handler);
    window.addEventListener('touchstart', handler);
    return () => {
      window.removeEventListener('click', handler);
      window.removeEventListener('keydown', handler);
      window.removeEventListener('touchstart', handler);
    };
  }, [employee]);

  // Auto-lock check — runs every 30s
  useEffect(() => {
    if (!employee) return;
    const interval = setInterval(() => {
      const raw = sessionStorage.getItem('wp_app_session');
      if (!raw) {
        setEmployee(null);
        setAutoLocked(true);
        endPinSession();
        pauseOperationsSession();
        setScreen('home');
        return;
      }
      try {
        const session = JSON.parse(raw) as AppSession;
        if (isSessionExpired(session)) {
          clearSession();
          setAutoLocked(true);
          endPinSession();
          pauseOperationsSession();
          setEmployee(null);
          setScreen('home');
        }
      } catch {
        clearSession();
        setEmployee(null);
        setAutoLocked(true);
        endPinSession();
        pauseOperationsSession();
        setScreen('home');
      }
    }, 30000);
    return () => clearInterval(interval);
  }, [employee]);

  const handleUnlock = (emp: AppEmployee) => {
    bindOperationsEmployee(emp.id);
    setEmployee(emp);
    setAutoLocked(false);
  };

  const handleLock = useCallback(() => {
    endPinSession();
    pauseOperationsSession();
    clearSession();
    setEmployee(null);
    setScreen('home');
  }, []);

  const handleAutoLockDismiss = () => {
    setAutoLocked(false);
  };

  if (restoring) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center">
        <div className="w-12 h-12 border-4 border-red-500/30 border-t-red-500 rounded-full animate-spin" />
      </div>
    );
  }

  if (!employee) {
    return (
      <div className="min-h-screen bg-slate-950 flex items-center justify-center">
        {autoLocked && (
          <div className="fixed top-0 left-0 right-0 z-[100] bg-amber-500/20 border-b border-amber-500/30 px-4 py-3 text-center">
            <p className="text-amber-300 text-sm font-semibold">
              You were auto-locked after {Math.round(getSessionTimeout() / 60000)} minutes of inactivity.
            </p>
            <button onClick={handleAutoLockDismiss} className="text-amber-400 text-xs mt-1">Dismiss</button>
          </div>
        )}
        <DeviceAccess onUnlock={handleUnlock} />
      </div>
    );
  }

  const renderScreen = () => {
    switch (screen) {
      case 'home': return <HomeScreen key={`home-${inquiryVersion}`} onNavigate={setScreen} employee={employee} />;
      case 'parts': return <PartsModule store={store} onExit={() => setScreen('home')} onNavigate={setScreen} isManager={employee.role === 'manager'} />;
      case 'inquiries': return <InquiriesScreen onNavigate={setScreen} onInquiriesChanged={bumpInquiries} />;
      case 'clockin': return <ClockInScreen onNavigate={setScreen} initialEmployee={employee} onLock={handleLock} />;
      case 'timesheet': return <TimesheetScreen onNavigate={setScreen} />;
      case 'settings': return <SettingsScreen onNavigate={setScreen} store={store} onLock={handleLock} employeeName={employee.name} />;
      case 'towing': return <TowingScreen onBack={() => setScreen('home')} onNavigate={setScreen} />;
      case 'work-orders':
      case 'operations':
        if (pairedDevice() && !usingDevicePin()) return (
          <div className="px-6 pt-20 text-white">
            <button type="button" onClick={()=>{handleLock();setScreen('work-orders');}} className="rounded-xl px-4 py-3 bg-red-600">Unlock Work Orders with paired PIN</button>
          </div>
        );
        return <OperationsScreen employeeId={employee.id} onBack={()=>setScreen('home')} onLock={handleLock} />;
      case 'shop': return (
        <Suspense fallback={<p role="status" className="p-8 text-white">Opening Shop…</p>}>
          <ShopScreen onNavigate={setScreen} />
        </Suspense>
      );
      case 'customer-accounts': return employee.role === 'manager' ? <CustomerAccountsScreen onNavigate={setScreen} employee={employee} /> : <HomeScreen onNavigate={setScreen} employee={employee} />;
      case 'messages': return <MessageCenter onNavigate={setScreen} employeeName={employee.name} />;
    }
  };

  const isModule = screen === 'towing' || screen === 'shop' || screen === 'parts';

  return (
    <div className="min-h-screen bg-slate-950">
      {!isModule && <BottomNav current={screen} onNavigate={setScreen} isManager={employee.role === 'manager'} />}
      <div className={isModule ? '' : 'lg:pl-60'}>
        <div className="max-w-7xl mx-auto">
          {renderScreen()}
        </div>
      </div>
    </div>
  );
}

export default App;
