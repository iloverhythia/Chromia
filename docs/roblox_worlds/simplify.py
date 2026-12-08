# Mesh simplification for far-away copies: edge collapse with quadric error,
# keeping only original vertices (so normals, colours and uvs stay as they were).
import heapq
import numpy as np


def _plane_quadric(n, d, w):
    a, b, c = n
    return np.array([a * a, a * b, a * c, a * d, b * b, b * c, b * d, c * c, c * d, d * d]) * w


def simplify(pos, tri, nrm=None, col=None, uv=None, lock_uv_seams=False, ratios=(0.5, 0.25, 0.12, 0.06), min_tris=12):
    """pos (n,3) float, tri (m,3) int (indices into pos). Returns a list of
    (tri_subset_as_vertex_indices (k,3), est_error) for each ratio reached."""
    pos = np.asarray(pos, dtype=np.float64)
    tri = np.asarray(tri, dtype=np.int64)
    if col is not None and len(col) != len(pos): col = None
    if uv is not None and len(uv) != len(pos): uv = None
    if nrm is not None and len(nrm) != len(pos): nrm = None
    ext = float(np.linalg.norm(pos.max(0) - pos.min(0))) or 1.0
    tol = ext * 1e-6
    key = np.round(pos / tol).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inv = inv.reshape(-1)
    npv = len(first)
    P = pos[first]
    T = inv[tri]
    ok = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])
    T = T[ok]
    A = tri[ok]
    m0 = len(T)
    if m0 < min_tris * 2:
        return []
    e1 = P[T[:, 1]] - P[T[:, 0]]
    e2 = P[T[:, 2]] - P[T[:, 0]]
    fn = np.cross(e1, e2)
    area2 = np.linalg.norm(fn, axis=1)
    good = area2 > 1e-14 * ext * ext
    T = T[good]; A = A[good]; fn = fn[good]; area2 = area2[good]
    m0 = len(T)
    fnu = fn / area2[:, None]
    fd = -np.einsum('ij,ij->i', fnu, P[T[:, 0]])
    # quadrics
    Q = np.zeros((npv, 10))
    w = area2 * 0.5
    a, b, c = fnu[:, 0], fnu[:, 1], fnu[:, 2]
    fq = np.stack([a * a, a * b, a * c, a * fd, b * b, b * c, b * fd, c * c, c * fd, fd * fd], axis=1) * w[:, None]
    for k in range(3):
        np.add.at(Q, T[:, k], fq)
    # edges -> faces (to find borders)
    edge_faces = {}
    for fi in range(m0):
        t = T[fi]
        for k in range(3):
            u, v = int(t[k]), int(t[(k + 1) % 3])
            e = (u, v) if u < v else (v, u)
            edge_faces.setdefault(e, []).append(fi)
    border_v = np.zeros(npv, dtype=bool)
    border_e = set()
    for e, fs in edge_faces.items():
        if len(fs) != 2:
            border_e.add(e)
            border_v[e[0]] = True
            border_v[e[1]] = True
            # a wall through the border edge keeps it in place
            for fi in fs:
                ed = P[e[1]] - P[e[0]]
                n2 = np.cross(ed, fnu[fi])
                ln = np.linalg.norm(n2)
                if ln > 0:
                    n2 /= ln
                    q = _plane_quadric(n2, -float(n2 @ P[e[0]]), float(ed @ ed) * 4.0)
                    Q[e[0]] += q
                    Q[e[1]] += q
    # attribute sets per welded vertex
    colset = None
    if col is not None:
        ck = np.round(np.asarray(col)[:, :4] * 64).astype(np.int64)
        ckey = ck[:, 0] * 1000000 + ck[:, 1] * 10000 + ck[:, 2] * 100 + (ck[:, 3] if ck.shape[1] > 3 else 0)
        colset = [set() for _ in range(npv)]
        for av in np.unique(A):
            colset[inv[av]].add(int(ckey[av]))
    locked = np.zeros(npv, dtype=bool)
    if lock_uv_seams and uv is not None:
        uk = np.round(np.asarray(uv) * 4096).astype(np.int64)
        seen = {}
        for av in np.unique(A):
            pv = int(inv[av])
            k2 = (int(uk[av, 0]), int(uk[av, 1]))
            if pv in seen and seen[pv] != k2:
                locked[pv] = True
            seen.setdefault(pv, k2)
    NR = np.asarray(nrm, dtype=np.float64) if nrm is not None else None
    faces = [list(map(int, t)) for t in T]
    favs = [list(map(int, t)) for t in A]
    alive = [True] * m0
    vfaces = [set() for _ in range(npv)]
    for fi, t in enumerate(faces):
        for v in t:
            vfaces[v].add(fi)
    Ql = [list(map(float, q)) for q in Q]
    Pl = [tuple(map(float, p)) for p in P]
    stamp = [0] * npv
    valive = [True] * npv
    err_at = [0.0] * npv  # how far things folded into this vertex may be from the surface
    heap = []
    cnt = 0

    def cost(u, v):
        qu = Ql[u]; qv = Ql[v]
        x, y, z = Pl[v]
        q = [qu[i] + qv[i] for i in range(10)]
        c2 = (q[0] * x * x + 2 * q[1] * x * y + 2 * q[2] * x * z + 2 * q[3] * x
              + q[4] * y * y + 2 * q[5] * y * z + 2 * q[6] * y
              + q[7] * z * z + 2 * q[8] * z + q[9])
        ux, uy, uz = Pl[u]
        l2 = (ux - x) ** 2 + (uy - y) ** 2 + (uz - z) ** 2
        return max(c2, 0.0) + l2 * 1e-7 * ext

    def neighbours(u):
        out = set()
        for fi in vfaces[u]:
            out.update(faces[fi])
        out.discard(u)
        return out

    def push(u, v):
        nonlocal cnt
        if locked[u]:
            return
        if border_v[u]:
            e = (u, v) if u < v else (v, u)
            if e not in border_e:
                return
        if colset is not None and not colset[u] <= colset[v]:
            return
        cnt += 1
        heapq.heappush(heap, (cost(u, v), cnt, u, v, stamp[u], stamp[v]))

    for (u, v) in edge_faces.keys():
        push(u, v)
        push(v, u)

    def tri_normal(pa, pb, pc):
        ax, ay, az = pb[0] - pa[0], pb[1] - pa[1], pb[2] - pa[2]
        bx, by, bz = pc[0] - pa[0], pc[1] - pa[1], pc[2] - pa[2]
        return (ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx)

    nalive = m0
    targets = sorted([max(min_tris, int(m0 * r)) for r in ratios], reverse=True)
    out = []
    ti = 0
    area_total = float(w.sum())
    while heap and ti < len(targets):
        c0, _, u, v, su, sv = heapq.heappop(heap)
        if not valive[u] or not valive[v] or stamp[u] != su or stamp[v] != sv:
            continue
        fu = vfaces[u]
        shared = [fi for fi in fu if v in faces[fi]]
        if not shared:
            continue
        # the two ends may only share the corners of the faces between them
        nu = neighbours(u); nv = neighbours(v)
        if len(nu & nv) != len(shared):
            continue
        bad = False
        pv_ = Pl[v]
        for fi in fu:
            f = faces[fi]
            if v in f:
                continue
            pts_old = [Pl[x] for x in f]
            pts_new = [pv_ if x == u else Pl[x] for x in f]
            n1 = tri_normal(*pts_old); n2 = tri_normal(*pts_new)
            d = n1[0] * n2[0] + n1[1] * n2[1] + n1[2] * n2[2]
            l1 = n1[0] ** 2 + n1[1] ** 2 + n1[2] ** 2
            l2 = n2[0] ** 2 + n2[1] ** 2 + n2[2] ** 2
            if l2 <= 1e-24 * ext ** 4 or d <= 0.3 * (l1 * l2) ** 0.5:
                bad = True
                break
        if bad:
            continue
        # which of v's own corners (normal / colour / uv) a moved corner takes
        v_avs = {}
        for fi in vfaces[v]:
            f = faces[fi]
            v_avs[favs[fi][f.index(v)]] = True
        v_avs = list(v_avs.keys())
        for fi in shared:
            alive[fi] = False
            nalive -= 1
            for x in faces[fi]:
                vfaces[x].discard(fi)
        for fi in list(vfaces[u]):
            f = faces[fi]
            k = f.index(u)
            f[k] = v
            old_av = favs[fi][k]
            best = v_avs[0]
            if len(v_avs) > 1:
                bs = -1e9
                for av in v_avs:
                    s = 0.0
                    if NR is not None:
                        s += float(NR[old_av] @ NR[av])
                    if colset is not None and ckey[av] != ckey[old_av]:
                        s -= 10.0
                    if uv is not None:
                        s -= float(np.abs(uv[av] - uv[old_av]).sum()) * 0.5
                    if s > bs:
                        bs = s; best = av
            favs[fi][k] = best
            vfaces[v].add(fi)
        vfaces[u] = set()
        valive[u] = False
        qu = Ql[u]; qv = Ql[v]
        Ql[v] = [qu[i] + qv[i] for i in range(10)]
        dist = ((Pl[u][0] - pv_[0]) ** 2 + (Pl[u][1] - pv_[1]) ** 2 + (Pl[u][2] - pv_[2]) ** 2) ** 0.5
        err_at[v] = max(err_at[v], err_at[u] + dist)
        stamp[v] += 1
        if border_v[u]:
            for x in neighbours(v):
                e_old = (u, x) if u < x else (x, u)
                if e_old in border_e:
                    border_e.add((v, x) if v < x else (x, v))
        for x in neighbours(v):
            push(v, x)
            push(x, v)
        while ti < len(targets) and nalive <= targets[ti]:
            idx = [favs[fi] for fi in range(m0) if alive[fi]]
            out.append(np.array(idx, dtype=np.int64))
            ti += 1
    return out


def closest_dist(pts, tris_p):
    """max over pts of the distance to the triangle soup tris_p (k,3,3); float32 batches"""
    pts = np.asarray(pts, dtype=np.float32)
    a = tris_p[:, 0].astype(np.float32); b = tris_p[:, 1].astype(np.float32); c = tris_p[:, 2].astype(np.float32)
    ab = b - a; ac = c - a
    out = np.zeros(len(pts), dtype=np.float32)
    step = max(1, int(2_000_000 // max(1, len(a))))
    for s in range(0, len(pts), step):
        p = pts[s:s + step][:, None, :]
        ap = p - a[None]
        d1 = (ab[None] * ap).sum(-1); d2 = (ac[None] * ap).sum(-1)
        bp = p - b[None]
        d3 = (ab[None] * bp).sum(-1); d4 = (ac[None] * bp).sum(-1)
        cp = p - c[None]
        d5 = (ab[None] * cp).sum(-1); d6 = (ac[None] * cp).sum(-1)
        va = d3 * d6 - d5 * d4; vb = d5 * d2 - d1 * d6; vc = d1 * d4 - d3 * d2
        denom = va + vb + vc
        denom = np.where(np.abs(denom) < 1e-30, 1e-30, denom)
        v = vb / denom; w_ = vc / denom
        # inside the face
        q = a[None] + ab[None] * v[..., None] + ac[None] * w_[..., None]
        inside = (va >= 0) & (vb >= 0) & (vc >= 0)
        best = np.where(inside, ((p - q) ** 2).sum(-1), np.inf)
        # the three edges
        for (o, e, pe) in ((a, ab, ap), (a, ac, ap), (b, c - b, bp)):
            t = (pe * e[None]).sum(-1) / np.maximum((e * e).sum(-1)[None], 1e-30)
            t = np.clip(t, 0.0, 1.0)
            q2 = o[None] + e[None] * t[..., None]
            best = np.minimum(best, ((p - q2) ** 2).sum(-1))
        out[s:s + step] = np.sqrt(best.min(1))
    return out
