/* COORDINATION & GESTION MUNICIPALE : accès à la base Supabase.
   Conçue et créée par Souleymane SY, Consultant spécialiste en gestion de projets (F’ASTACO Consulting). © 2026 Souleymane SY. Tous droits réservés.
   Offre à l'application la même interface que la base précédente :
   db.collection(c).add / onSnapshot / orderBy / limit / get, db.doc(c/id).set / update / delete / onSnapshot.
   La rubrique « rh » (dossier administratif) est rangée à part pour que seuls les habilités la lisent. */
(function () {
  const SB_URL = 'https://fhumtblpaqfcmvolfqmo.supabase.co';
  const SB_KEY = 'sb_publishable_3WSJxy7oMCvwdCmE2FB_Zw_YkDEbwRG';
  const DOMAINE = '@agents.coordination-municipale.local';
  const sb = supabase.createClient(SB_URL, SB_KEY, { auth: { persistSession: true, autoRefreshToken: true, storageKey: 'cm-session' } });

  const cache = new Map();        // col -> Map(id -> data)
  const ecoute = new Map();       // col -> Set(fn)
  const charge = new Set();       // collections déjà chargées
  let canal = null;
  const split = p => { const s = String(p).split('/'); return { col: s.slice(0, -1).join('/'), id: s[s.length - 1] } };
  const coll = c => { if (!cache.has(c)) cache.set(c, new Map()); return cache.get(c) };
  const nouvelId = () => { const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'; let s = ''; const r = crypto.getRandomValues(new Uint8Array(20)); for (const x of r) s += a[x % 62]; return s };
  const erreur = e => { const x = new Error(e?.message || 'Erreur'); const m = String(e?.message || '') + ' ' + String(e?.code || ''); x.code = /row-level security|42501|Non autoris|permission/i.test(m) ? 'invalid_argument' : /quota|exceeded|too large|413/i.test(m) ? 'quota_exceeded' : 'unknown'; x.message = e?.message || ''; return x };

  // Fusion utilisateurs + rh
  const vue = (col, id, data) => {
    if (col === 'utilisateurs') { const rh = cache.get('rh')?.get(id), sal = cache.get('sal')?.get(id); if (!rh && !sal) return { ...data }; return { ...data, rh: { ...(rh || {}), ...(sal && 'salaire' in sal ? { salaire: sal.salaire } : {}) } } }
    return data;
  };
  const instantane = col => {
    const m = coll(col);
    return { docs: [...m].map(([id, d]) => ({ id, data: () => vue(col, id, d), exists: true })), metadata: { fromCache: !charge.has(col) }, size: m.size, empty: !m.size };
  };
  let attente = new Set(), minuterie = 0;
  const signale = col => {
    attente.add(col); if (col === 'rh' || col === 'sal') attente.add('utilisateurs');
    clearTimeout(minuterie);
    minuterie = setTimeout(() => { const L = attente; attente = new Set(); for (const c of L) for (const f of ecoute.get(c) || []) try { f() } catch (e) { console.error(e) } }, 40);
  };

  async function chargeCol(col) {
    const m = new Map(); let de = 0;
    for (;;) {
      const { data, error } = await sb.from('docs').select('id,data').eq('col', col).range(de, de + 999);
      if (error) throw erreur(error);
      for (const r of data) m.set(r.id, r.data);
      if (data.length < 1000) break; de += 1000;
    }
    cache.set(col, m); charge.add(col); signale(col);
  }
  function demarreDirect() {
    if (canal) return;
    canal = sb.channel('docs-direct').on('postgres_changes', { event: '*', schema: 'public', table: 'docs' }, p => {
      const r = p.new && p.new.col ? p.new : p.old; if (!r?.col) return;
      if (p.eventType === 'DELETE') coll(r.col).delete(r.id); else coll(r.col).set(r.id, p.new.data);
      signale(r.col);
    }).subscribe(st => { if (st === 'SUBSCRIBED') for (const c of charge) chargeCol(c).catch(() => {}) });
  }
  // Recharge tout au retour en ligne ou quand l'application revient au premier plan.
  const rafraichit = () => { for (const c of [...charge]) chargeCol(c).catch(() => {}) };
  addEventListener('online', rafraichit);
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && Date.now() - (rafraichit.t || 0) > 60000) { rafraichit.t = Date.now(); rafraichit() } });

  function abonne(col, fn, err) {
    if (!ecoute.has(col)) ecoute.set(col, new Set());
    ecoute.get(col).add(fn);
    if (!charge.has(col) && !chargeCol.en?.[col]) { (chargeCol.en ||= {})[col] = 1; chargeCol(col).catch(e => { delete chargeCol.en[col]; err && err(e) }) }
    else if (charge.has(col)) setTimeout(fn, 0);
    demarreDirect();
    return () => ecoute.get(col).delete(fn);
  }

  // Salaire rangé à part (rubrique « sal », correctif 8) ; tant que le correctif n'est pas lancé, il reste dans le dossier « rh ».
  let salSep = null;
  async function salMode() { if (salSep === null) { const { error } = await sb.rpc('cm_salaire_lisible'); salSep = !error } return salSep }
  async function ecritRh(id, rh) {
    if (!(rh && typeof rh === 'object')) { await supprime('rh', id); if (cache.get('sal')?.has(id)) await supprime('sal', id).catch(() => {}); return }
    if (!(await salMode()) || !('salaire' in rh)) return ecrit('rh', id, rh);
    const { salaire, ...reste } = rh; await ecrit('rh', id, reste); await ecrit('sal', id, { salaire });
  }
  async function ecrit(col, id, data) {
    if (col === 'utilisateurs' && data && 'rh' in data) {
      const { rh, ...reste } = data; data = reste;
      await ecritRh(id, rh);
    }
    // le serveur donne lui-même le code et la référence d'un contribuable, le numéro d'une demande de salle : on relit ce qu'il a enregistré
    const q = sb.from('docs').upsert({ col, id, data }, { onConflict: 'col,id' });
    const { data: L, error } = await (col === 'entrees' && ['contribuables', 'salle_mjsc'].includes(data?.registreId) ? q.select('data') : q);
    if (error) throw erreur(error);
    if (L?.[0]?.data) data = L[0].data;
    coll(col).set(id, data); signale(col);
  }
  async function fusionne(col, id, patch) {
    if (col === 'utilisateurs' && patch && 'rh' in patch) {
      const { rh, ...reste } = patch; patch = reste;
      await ecritRh(id, rh);
      if (!Object.keys(patch).length) return;
    }
    const { data, error } = await sb.rpc('cm_fusion', { p_col: col, p_id: id, p_patch: patch });
    if (error) throw erreur(error);
    if (data == null) throw erreur({ message: 'Fiche introuvable ou non autorisée', code: '42501' });
    coll(col).set(id, data); signale(col);
  }
  // Opérations faites en une seule fois par le serveur (paiements, reçus, relances, archivage : correctif 15).
  // Erreur « sans_reponse » : on ne sait pas si le serveur a enregistré ; la même demande peut être renvoyée sans risque de doublon.
  async function operation(fn, args) {
    const stop = new AbortController(), delai = setTimeout(() => stop.abort(), 20000); let r;
    try { r = await sb.rpc(fn, args).abortSignal(stop.signal) } catch (e) { r = { error: { message: String(e?.message || e) }, status: 0 } } finally { clearTimeout(delai) }
    const { data, error, status } = r;
    if (error) {
      const x = new Error(error.message || ''); x.code = 'refus';
      if (error.code === 'PGRST202' || error.code === '42883') x.message = `Le serveur n'a pas encore reçu le correctif ${/salle|plaques/.test(fn) ? 17 : 15} : rien n'est enregistré. Prévenez l'administrateur.`;
      else if (status === 401 || /^PGRST30/.test(error.code || '')) x.message = 'Votre session a expiré : reconnectez-vous, puis recommencez.';
      else if (!status || status >= 500 && !error.code) x.code = 'sans_reponse';
      throw x;
    }
    if (!data || !data.data && !data.annulation && !data.fiches) { const x = new Error(''); x.code = 'sans_reponse'; throw x }
    for (const x of data.fiches || []) coll('entrees').set(x.id, x.data);
    if (data.data) coll('entrees').set(data.fiche || args.p_id, data.data); if (data.annulation) { coll('annulations').set(data.annulation.id, data.annulation.data); signale('annulations') } if (data.recouvrement) coll('entrees').set(data.recouvrement.id, data.recouvrement.data);
    signale('entrees'); return data;
  }
  async function supprime(col, id) {
    const { error } = await sb.from('docs').delete().eq('col', col).eq('id', id);
    if (error) throw erreur(error);
    coll(col).delete(id); signale(col);
    if (col === 'utilisateurs' && cache.get('rh')?.has(id)) await supprime('rh', id).catch(() => {});
    if (col === 'utilisateurs' && cache.get('sal')?.has(id)) await supprime('sal', id).catch(() => {});
  }

  function requete(col, tri, lim) {
    const lignes = () => {
      let L = instantane(col).docs;
      if (tri) L = L.slice().sort((a, b) => { const x = a.data()[tri.f], y = b.data()[tri.f]; const c = x < y ? -1 : x > y ? 1 : 0; return tri.d === 'desc' ? -c : c });
      if (lim) L = L.slice(0, lim);
      return { docs: L, metadata: { fromCache: !charge.has(col) }, size: L.length, empty: !L.length };
    };
    return {
      orderBy: (f, d) => requete(col, { f, d }, lim),
      limit: n => requete(col, tri, n),
      onSnapshot: (fn, err) => { const extra = col === 'utilisateurs' ? abonne('rh', () => {}, () => {}) : null, extra2 = col === 'utilisateurs' ? abonne('sal', () => {}, () => {}) : null; const off = abonne(col, () => fn(lignes()), err); return () => { off(); extra && extra(); extra2 && extra2() } },
      get: async () => { await chargeCol(col); return lignes() },
      add: async data => { const id = nouvelId(); await ecrit(col, id, data); return { id } },
      doc: id => document_(col + '/' + id)
    };
  }
  function document_(path) {
    const { col, id } = split(path);
    const snap = () => { const d = coll(col).get(id); return { id, exists: d !== undefined, data: () => d === undefined ? undefined : vue(col, id, d) } };
    return {
      id,
      lu: async () => coll(col).get(id) || {},
      set: data => ecrit(col, id, data),
      update: patch => fusionne(col, id, patch),
      delete: () => supprime(col, id),
      get: async () => { await chargeCol(col); return snap() },
      onSnapshot: (fn, err) => abonne(col, () => fn(snap()), err)
    };
  }
  const db = { collection: c => requete(c), doc: p => document_(p) };

  // Fichiers : espace privé « fichiers », liens signés valables 1 heure, créés seulement si le serveur autorise la lecture de la fiche.
  const liens = new Map(), demandes = new Set(); let lot = 0;
  const assets = {
    async upload(f) {
      const ext = (String(f.name || '').match(/\.[a-z0-9]{2,5}$/i)?.[0] || '').toLowerCase();
      const id = nouvelId() + ext;
      const { error } = await sb.storage.from('fichiers').upload(id, f, { contentType: f.type || 'application/octet-stream', upsert: false });
      if (error) throw erreur(error);
      liens.delete(id);
      return { id };
    },
    async uploadAs(id, f) {
      const { error } = await sb.storage.from('fichiers').upload(id, f, { contentType: f.type || 'application/octet-stream', upsert: false });
      if (error && !/exist|duplicate|409/i.test(String(error.message || '') + ' ' + String(error.statusCode || ''))) throw erreur(error);
      liens.delete(id);
      return { id };
    },
    async diagnostic(ids) {
      const out = { liste: null, erreurListe: '', liens: {} };
      const l = await sb.storage.from('fichiers').list('', { limit: 1000 });
      if (l.error) out.erreurListe = l.error.message || String(l.error); else out.liste = (l.data || []).map(x => x.name);
      if (ids.length) {
        const r = await sb.storage.from('fichiers').createSignedUrls(ids, 600);
        if (r.error) for (const id of ids) out.liens[id] = 'Erreur : ' + (r.error.message || r.error);
        else for (const id of ids) { const x = (r.data || []).find(y => y.path === id); out.liens[id] = x?.signedUrl ? 'ok' : 'Erreur : ' + (x?.error || 'introuvable') }
      }
      return out;
    },
    // Lien neuf : le serveur vérifie le droit de lecture au moment de l'ouverture.
    async lien(id) { const { data } = await sb.storage.from('fichiers').createSignedUrl(id, 3600); return data?.signedUrl || '' },
    async listeTout() {
      const L = [];
      for (let de = 0; ; de += 1000) { const { data, error } = await sb.storage.from('fichiers').list('', { limit: 1000, offset: de, sortBy: { column: 'name', order: 'asc' } }); if (error) throw erreur(error); L.push(...data.filter(x => x.id)); if (data.length < 1000) return L }
    },
    async telecharge(id) { const { data, error } = await sb.storage.from('fichiers').download(id); if (error) throw erreur(error); return data },
    oublie() { liens.clear() },
    url(id, onReady) {
      const l = liens.get(id);
      if (l && l.t > Date.now()) return l.u;
      if (!demandes.has(id)) {
        demandes.add(id); clearTimeout(lot);
        lot = setTimeout(async () => {
          const ids = [...demandes]; demandes.clear();
          const { data } = await sb.storage.from('fichiers').createSignedUrls(ids, 3600);
          // Un fichier absent n'est redemandé qu'après 5 minutes (évite les demandes en boucle).
          for (const id of ids) { const r = (data || []).find(x => x.path === id); liens.set(id, r?.signedUrl ? { u: r.signedUrl, t: Date.now() + 3300000 } : { u: '', t: Date.now() + 300000 }) }
          onReady && onReady();
        }, 30);
      }
      return '';
    }
  };

  // Comptes
  const auth = {
    sb,
    domaine: DOMAINE,
    async session() { const { data } = await sb.auth.getSession(); return data.session },
    async connexion(login, mdp) {
      const { data, error } = await sb.auth.signInWithPassword({ email: String(login).trim().toLowerCase() + DOMAINE, password: mdp });
      if (error) throw error; return data.session;
    },
    async deconnexion() { try { await sb.removeAllChannels() } catch (e) {} await sb.auth.signOut(); assets.oublie(); cache.clear(); charge.clear(); canal = null },
    async monCompte() { const { data: u } = await sb.auth.getSession(); const id = u?.session?.user?.id; if (!id) return null; const { data } = await sb.from('comptes').select('*').eq('uid', id).maybeSingle(); return data },  // filtré sur son propre compte : un administrateur lit aussi les autres comptes
    async comptes() { const { data, error } = await sb.from('comptes').select('*').order('login'); if (error) throw erreur(error); return data || [] },
    async creer(login, mdp, agent, admin) { const { data, error } = await sb.rpc('cm_creer_compte', { p_login: login, p_mdp: mdp, p_agent: agent || null, p_admin: !!admin }); if (error) throw error; return data },
    async motDePasse(uid, mdp) { const { error } = await sb.rpc('cm_mot_de_passe', { p_uid: uid, p_mdp: mdp }); if (error) throw error },
    async majCompte(uid, agent, actif, admin) { const { error } = await sb.rpc('cm_compte_maj', { p_uid: uid, p_agent: agent || null, p_actif: !!actif, p_admin: !!admin }); if (error) throw error },
    async supprimer(uid) { const { error } = await sb.rpc('cm_compte_supprimer', { p_uid: uid }); if (error) throw error },
    // Deuxième code (application d'authentification). Le contrôle est fait par la base (correctif 14).
    async code2Requis(c) { if (!c?.code2) return false; const { data } = await sb.auth.mfa.getAuthenticatorAssuranceLevel(); return data?.currentLevel !== 'aal2' },
    async code2Telephone() { const { data, error } = await sb.auth.mfa.listFactors(); if (error) throw error; return data.totp.find(f => f.status === 'verified') || null },
    async code2Preparer() {
      const { data: L, error: e1 } = await sb.auth.mfa.listFactors(); if (e1) throw e1;
      for (const f of L.all) if (f.status !== 'verified') await sb.auth.mfa.unenroll({ factorId: f.id });  // essais abandonnés
      const { data, error } = await sb.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'Téléphone', issuer: 'Coordination Municipale' });
      if (error) throw error; return { id: data.id, qr: data.totp.qr_code, cle: data.totp.secret };
    },
    async code2Valider(code, id) {
      if (!id) { const f = await this.code2Telephone(); if (!f) throw Object.assign(new Error('Aucun téléphone enregistré'), { code: 'aucun_telephone' }); id = f.id }
      const { error } = await sb.auth.mfa.challengeAndVerify({ factorId: id, code }); if (error) throw error;
    },
    async code2Etat() { const { data, error } = await sb.rpc('cm_code2_etat'); if (error) throw erreur(error); return new Set(data || []) },
    async code2Exiger(uid, oui) { const { error } = await sb.rpc('cm_code2_exiger', { p_uid: uid, p_oui: !!oui }); if (error) throw error },
    async code2Reinitialiser(uid) { const { error } = await sb.rpc('cm_code2_reinitialiser', { p_uid: uid }); if (error) throw error },
    surChangement(fn) { sb.auth.onAuthStateChange((ev, s) => fn(ev, s)) }
  };

  // annulations déjà lues par ce compte ; sans correctif 15 : null
  async function annulationsVues(ids) { const { data, error } = await sb.rpc('cm_annulations_vues', { p_ids: ids || [] }); if (error) { if (error.code === 'PGRST202') return null; throw erreur(error) } return data || [] }
  window.CM = { db, assets, auth, ecrit, operation, annulationsVues };
})();
