// DBW Jobs: office-only user management (create login, set password, remove login)
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

function adminKey(): string {
  try { const k = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}'); if (k.default) return k.default; } catch (_) { /* fall through */ }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  try {
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, adminKey(), { auth: { persistSession: false, autoRefreshToken: false } });
    const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
    const { data: u, error: ue } = await admin.auth.getUser(token);
    if (ue || !u?.user) return json({ error: 'Please sign in again.' }, 401);
    const { data: me } = await admin.from('profiles').select('role').eq('user_id', u.user.id).maybeSingle();
    if (me?.role !== 'office') return json({ error: 'Only office users can manage logins.' }, 403);

    const body = await req.json();
    const action = String(body.action || '');

    if (action === 'create') {
      const email = String(body.email || '').trim().toLowerCase();
      const password = String(body.password || '');
      const invite = !password;
      const redirectTo = String(body.redirectTo || '') || undefined;
      const role = body.role === 'office' ? 'office' : 'engineer';
      const name = String(body.name || '').trim();
      const engineerId = body.engineerId ? String(body.engineerId) : null;
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: 'Enter a valid email address.' }, 400);
      if (!invite && password.length < 8) return json({ error: 'Password must be at least 8 characters.' }, 400);
      if (role === 'engineer' && !engineerId) return json({ error: 'Pick which engineer this login is for.' }, 400);
      // invite: Supabase emails a welcome link so they choose their own password
      const { data: c, error: ce } = invite
        ? await admin.auth.admin.inviteUserByEmail(email, { data: { name }, redirectTo })
        : await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { name } });
      if (ce || !c?.user) return json({ error: ce?.message || 'Could not create the login.' }, 400);
      const { error: pe } = await admin.from('profiles').insert({ user_id: c.user.id, email, name, role, engineer_id: role === 'engineer' ? engineerId : null });
      if (pe) { await admin.auth.admin.deleteUser(c.user.id); return json({ error: pe.message }, 400); }
      return json({ ok: true, userId: c.user.id, invited: invite });
    }

    if (action === 'reset') { // send a set-password email to an existing login
      const userId = String(body.userId || '');
      const { data: t, error: te } = await admin.auth.admin.getUserById(userId);
      if (te || !t?.user?.email) return json({ error: te?.message || 'Login not found.' }, 400);
      const redirectTo = String(body.redirectTo || '') || undefined;
      const { error } = t.user.email_confirmed_at
        ? await admin.auth.resetPasswordForEmail(t.user.email, { redirectTo })
        : await admin.auth.admin.inviteUserByEmail(t.user.email, { data: t.user.user_metadata, redirectTo });
      if (error) return json({ error: error.message }, 400);
      return json({ ok: true });
    }

    if (action === 'email') { // office changes someone's sign-in email (takes effect straight away)
      const userId = String(body.userId || '');
      const email = String(body.email || '').trim().toLowerCase();
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: 'Enter a valid email address.' }, 400);
      const { error } = await admin.auth.admin.updateUserById(userId, { email, email_confirm: true });
      if (error) return json({ error: /already/i.test(error.message) ? 'Another login already uses that email.' : error.message }, 400);
      await admin.from('profiles').update({ email }).eq('user_id', userId);
      return json({ ok: true });
    }

    if (action === 'password') {
      const userId = String(body.userId || '');
      const password = String(body.password || '');
      if (password.length < 8) return json({ error: 'Password must be at least 8 characters.' }, 400);
      const { error } = await admin.auth.admin.updateUserById(userId, { password });
      if (error) return json({ error: error.message }, 400);
      return json({ ok: true });
    }

    if (action === 'remove') {
      const userId = String(body.userId || '');
      if (userId === u.user.id) return json({ error: 'You cannot remove your own login.' }, 400);
      const { error } = await admin.auth.admin.deleteUser(userId);
      if (error) return json({ error: error.message }, 400);
      return json({ ok: true });
    }

    return json({ error: 'Unknown action.' }, 400);
  } catch (e) {
    return json({ error: (e as Error).message || 'Something went wrong.' }, 500);
  }
});

