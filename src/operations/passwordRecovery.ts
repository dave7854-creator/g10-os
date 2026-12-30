import {createRecoveryClient, verifyOperationsStaff} from './operationsClient';

const redirectTo = 'https://fortpeckauto.com/operations-callback.html';

export type Recovery =
  | {kind:'request' | 'invalid'}
  | {kind:'verify'; access_token:string; refresh_token:string};

export function readRecovery(location:Pick<Location,'search'|'hash'>):Recovery|null {
  const query = new URLSearchParams(location.search);
  const fragment = new URLSearchParams(location.hash.slice(1));
  if ([query, fragment].some(p => p.has('error') || p.has('error_code'))) return {kind:'invalid'};
  if (fragment.get('type') === 'recovery') {
    const access_token = fragment.get('access_token');
    const refresh_token = fragment.get('refresh_token');
    return access_token && refresh_token ? {kind:'verify', access_token, refresh_token} : {kind:'invalid'};
  }
  if (query.get('type') === 'recovery' || query.get('reset') === 'link') return {kind:'invalid'};
  if (query.get('reset') === '1') return {kind:'request'};
  return null;
}

export async function requestReset(email:string) {
  const client = createRecoveryClient();
  const {error} = await client.auth.resetPasswordForEmail(email.trim(), {redirectTo});
  if (error?.status === 429 || error?.code === 'over_email_send_rate_limit') return 'limited';
  if (error && error.code !== 'user_not_found') throw Error('Request failed');
  return 'sent';
}

export async function openReset({access_token, refresh_token}:Extract<Recovery,{kind:'verify'}>) {
  const client = createRecoveryClient();
  const close = async () => {
    try { await client.auth.signOut({scope:'local'}); } catch { /* In-memory session only. */ }
  };
  try {
    const result = await client.auth.setSession({access_token, refresh_token});
    if (result.error || !result.data.session) throw Error('Invalid recovery session');
    const user = await verifyOperationsStaff(client);
    if (!user.email) throw Error('Missing staff address');
    return {
      email:user.email,
      async save(password:string, confirm:string) {
        if (password.length < 12) return 'Use at least 12 characters.';
        if (password !== confirm) return 'The passwords do not match. Please try again.';
        const {data, error} = await client.auth.updateUser({password});
        if (error?.code === 'same_password') return 'Choose a different password from your last one.';
        if (error?.code === 'weak_password') return 'Choose a stronger password with a mix of letters, numbers and symbols.';
        if (error || data.user?.id !== user.id) throw Error('Password update failed');
        await close();
        return '';
      }
    };
  } catch {
    await close();
    throw Error('Could not verify the recovery link');
  }
}
