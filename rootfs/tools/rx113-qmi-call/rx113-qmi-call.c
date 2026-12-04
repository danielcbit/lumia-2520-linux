/*
 * rx113-qmi-call: raw-QMUX LTE data session for the Lumia 2520 (MSM8974) modem.
 *
 * Why: on this Windows-era modem the A2 link layer must be switched to raw-ip
 * with the legacy QMI CTL Set Data Format (0x26), not WDA (0x20 crashes the
 * MSS), and that setting only lasts while the opener keeps the QMI port open.
 * libqmi/qmi-proxy/ModemManager made that racy (see docs/CELLULAR-BRINGUP.md,
 * runs m3-ctlraw5/6/7), so this one process owns /dev/wwan0qmi0 for the whole
 * session: CTL sync + raw-ip, radio online, wait for PS attach, WDS bind +
 * start network, write the IP settings to a state file, then hold the port
 * and the call until SIGTERM/SIGINT (then stop network and release CIDs).
 *
 * Never does voice/SMS/USSD/emergency; only DMS operating mode (online),
 * NAS serving-system reads, WDA data-format reads and WDS data calls.
 *
 * Build: arm-linux-gnueabihf-gcc -O2 -static -Wall -o rx113-qmi-call rx113-qmi-call.c
 * Usage: rx113-qmi-call [-d /dev/wwan0qmi0] -a APN [-p 0x0e04] [-s state.env]
 *                       [-n] (no CTL raw-ip)  [-q] (no CTL sync)  [-t secs] (hold time, 0=forever)
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum { SVC_CTL = 0, SVC_WDS = 1, SVC_DMS = 2, SVC_NAS = 3, SVC_WDA = 0x1a };

static int fd = -1;
static uint16_t txn_seq = 1;
static volatile sig_atomic_t stop_req;

static double now(void) {
	struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}
static double t0;
static void logf_(const char *fmt, ...) {
	va_list ap; va_start(ap, fmt);
	printf("[%7.2f] ", now() - t0); vprintf(fmt, ap); printf("\n"); fflush(stdout);
	va_end(ap);
}
#define LOG(...) logf_(__VA_ARGS__)

/* ---------- TLV builder ---------- */
struct tlvbuf { uint8_t b[512]; int n; };
static void tlv(struct tlvbuf *t, uint8_t type, const void *v, uint16_t len) {
	t->b[t->n++] = type; t->b[t->n++] = len & 0xff; t->b[t->n++] = len >> 8;
	memcpy(t->b + t->n, v, len); t->n += len;
}
static void tlv8(struct tlvbuf *t, uint8_t type, uint8_t v) { tlv(t, type, &v, 1); }
static void tlv16(struct tlvbuf *t, uint8_t type, uint16_t v) { uint8_t x[2] = { v, v >> 8 }; tlv(t, type, x, 2); }
static void tlv32(struct tlvbuf *t, uint8_t type, uint32_t v) {
	uint8_t x[4] = { v, v >> 8, v >> 16, v >> 24 }; tlv(t, type, x, 4);
}

/* ---------- received message ---------- */
struct msg {
	uint8_t svc, cid, flags; uint16_t txn, id, tlvlen; const uint8_t *tlv;
	uint8_t raw[4096]; int rawlen;
};
static const uint8_t *find_tlv(const struct msg *m, uint8_t type, uint16_t *len) {
	int o = 0;
	while (o + 3 <= m->tlvlen) {
		uint8_t t = m->tlv[o]; uint16_t l = m->tlv[o + 1] | m->tlv[o + 2] << 8;
		if (o + 3 + l > m->tlvlen) break;
		if (t == type) { if (len) *len = l; return m->tlv + o + 3; }
		o += 3 + l;
	}
	return NULL;
}
static uint16_t rd16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t rd32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
/* QMI result TLV 0x02: returns 0 ok, else QMI error code (or -1 when absent) */
static int qresult(const struct msg *m) {
	uint16_t l; const uint8_t *r = find_tlv(m, 0x02, &l);
	if (!r || l < 4) return -1;
	return rd16(r) ? rd16(r + 2) : 0;
}

static int send_msg(uint8_t svc, uint8_t cid, uint16_t id, const struct tlvbuf *t, uint16_t *txn_out) {
	uint8_t b[600]; int n = 0, hl = svc == SVC_CTL ? 6 : 7, tl = t ? t->n : 0;
	uint16_t txn = txn_seq++;
	if (svc == SVC_CTL) { txn &= 0xff; if (!txn) txn = txn_seq++ & 0xff; }
	uint16_t qlen = 5 + hl + tl;          /* length excludes the 0x01 marker */
	b[n++] = 0x01; b[n++] = qlen & 0xff; b[n++] = qlen >> 8; b[n++] = 0x00; b[n++] = svc; b[n++] = cid;
	b[n++] = 0x00;                        /* request */
	if (svc == SVC_CTL) b[n++] = txn; else { b[n++] = txn & 0xff; b[n++] = txn >> 8; }
	b[n++] = id & 0xff; b[n++] = id >> 8; b[n++] = tl & 0xff; b[n++] = tl >> 8;
	if (tl) { memcpy(b + n, t->b, tl); n += tl; }
	ssize_t w = write(fd, b, n);
	if (w != n) { LOG("write svc=%u id=0x%04x failed: %s", svc, id, w < 0 ? strerror(errno) : "short"); return -1; }
	*txn_out = txn;
	return 0;
}

static void log_indication(const struct msg *m);

/* read one QMUX message; 1 = got one, 0 = timeout, -1 = error */
static int read_msg(struct msg *m, int timeout_ms) {
	struct pollfd p = { .fd = fd, .events = POLLIN };
	int r = poll(&p, 1, timeout_ms);
	if (r <= 0) return r < 0 && errno != EINTR ? -1 : 0;
	if (p.revents & (POLLERR | POLLHUP | POLLNVAL)) { LOG("port poll revents 0x%x", p.revents); return -1; }
	ssize_t n = read(fd, m->raw, sizeof m->raw);
	if (n < 0) { if (errno == EAGAIN || errno == EINTR) return 0; LOG("read: %s", strerror(errno)); return -1; }
	if (n < 12 || m->raw[0] != 0x01) { LOG("ignoring %zd-byte non-QMUX read", n); return 0; }
	m->rawlen = n; m->svc = m->raw[4]; m->cid = m->raw[5];
	const uint8_t *s = m->raw + 6;
	m->flags = s[0];
	if (m->svc == SVC_CTL) { m->txn = s[1]; m->id = rd16(s + 2); m->tlvlen = rd16(s + 4); m->tlv = s + 6; }
	else { m->txn = rd16(s + 1); m->id = rd16(s + 3); m->tlvlen = rd16(s + 5); m->tlv = s + 7; }
	if ((m->tlv - m->raw) + m->tlvlen > n) m->tlvlen = n - (m->tlv - m->raw);
	return 1;
}
static int is_resp(const struct msg *m) { return m->svc == SVC_CTL ? (m->flags & 0x03) == 0x01 : (m->flags & 0x06) == 0x02; }

/* request/response; returns QMI result (0 ok, >0 qmi error, -1 transport/timeout) */
static int request(uint8_t svc, uint8_t cid, uint16_t id, const struct tlvbuf *t, struct msg *out, int timeout_ms) {
	uint16_t txn;
	if (send_msg(svc, cid, id, t, &txn)) return -1;
	double end = now() + timeout_ms / 1000.0;
	for (;;) {
		int left = (int)((end - now()) * 1000);
		if (left <= 0) { LOG("timeout svc=%u cid=%u id=0x%04x txn=%u", svc, cid, id, txn); return -1; }
		int r = read_msg(out, left);
		if (r < 0) return -1;
		if (r == 0) continue;
		if (is_resp(out) && out->svc == svc && out->cid == cid && out->id == id && out->txn == txn)
			return qresult(out);
		if (!is_resp(out)) log_indication(out);
		else LOG("stray response svc=%u cid=%u id=0x%04x txn=%u", out->svc, out->cid, out->id, out->txn);
	}
}

static const char *ip4(uint32_t v, char *buf) {   /* QMI carries IPv4 as LE u32 of the host-order address */
	sprintf(buf, "%u.%u.%u.%u", v >> 24, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff); return buf;
}

static void log_indication(const struct msg *m) {
	uint16_t l; const uint8_t *v;
	if (m->svc == SVC_WDS && m->id == 0x0022 && (v = find_tlv(m, 0x01, &l)) && l >= 2) {
		uint16_t rl; const uint8_t *r = find_tlv(m, 0x10, &rl);
		LOG("IND WDS packet service status: %s%s%s%u", v[0] == 2 ? "CONNECTED" : v[0] == 1 ? "DISCONNECTED" : "other",
		    v[1] ? " (reconfig)" : "", r ? " end-reason=" : "", r ? rd16(r) : 0);
		if (v[0] == 1) stop_req = 2;
		return;
	}
	LOG("IND svc=%u cid=%u id=0x%04x (%u TLV bytes)", m->svc, m->cid, m->id, m->tlvlen);
}

static uint8_t alloc_cid(uint8_t svc) {
	struct tlvbuf t = { .n = 0 }; struct msg m; uint16_t l;
	tlv8(&t, 0x01, svc);
	int r = request(SVC_CTL, 0, 0x0022, &t, &m, 10000);
	const uint8_t *v = find_tlv(&m, 0x01, &l);
	if (r || !v || l < 2) { LOG("CTL allocate CID for svc %u failed (%d)", svc, r); return 0; }
	LOG("CTL allocated cid %u for svc %u", v[1], svc);
	return v[1];
}
static void release_cid(uint8_t svc, uint8_t cid) {
	struct tlvbuf t = { .n = 0 }; struct msg m; uint8_t x[2] = { svc, cid };
	if (!cid) return;
	tlv(&t, 0x01, x, 2);
	int r = request(SVC_CTL, 0, 0x0023, &t, &m, 5000);
	LOG("CTL release svc %u cid %u -> %d", svc, cid, r);
}

static void on_sig(int s) { (void)s; stop_req = 1; }

/* Bisect aid: RX113_REPLAY=<file> replays QMI requests (one per line:
 * "<svc-hex> <msgid-hex> [<tlv-hex>]<b>:<b>:... ...", '#' comments) on extra
 * clients after registration and before the data-port bind.  The CIDs stay
 * allocated until exit, like ModemManager's.  Responses are logged, errors ignored. */
static uint8_t rp_cid[256], rp_data_wds;
static void replay(const char *path) {
	FILE *f = fopen(path, "r");
	if (!f) { LOG("replay: cannot open %s", path); return; }
	char line[1024]; int n = 0;
	while (fgets(line, sizeof line, f) && !stop_req) {
		char *p = line; while (*p == ' ' || *p == '\t') p++;
		if (*p == '#' || *p == '\n' || !*p) continue;
		unsigned svc, id; int off, onData = 0;
		if (*p == 'D' && p[1] == ' ') { onData = 1; p += 2; }
		if (sscanf(p, "%x %x%n", &svc, &id, &off) < 2 || svc > 255 || svc == SVC_CTL) continue;
		p += off;
		struct tlvbuf t; t.n = 0;
		char *q;
		while ((q = strchr(p, '['))) {
			unsigned ty; uint8_t val[256]; int vl = 0;
			if (sscanf(q, "[%x]%n", &ty, &off) < 1) break;
			p = q + off;
			while (vl < 256) {
				unsigned b; int o2;
				if (sscanf(p, "%2x%n", &b, &o2) < 1) break;
				val[vl++] = b; p += o2;
				if (*p == ':') p++; else break;
			}
			tlv(&t, ty, val, vl);
		}
		uint8_t cid;
		if (onData) { if (svc != SVC_WDS || !rp_data_wds) continue; cid = rp_data_wds; }
		else {
			if (!rp_cid[svc] && !(rp_cid[svc] = alloc_cid(svc))) { LOG("replay: no cid for svc 0x%02x", svc); continue; }
			cid = rp_cid[svc];
		}
		struct msg m;
		int r = request(svc, cid, id, &t, &m, 6000);
		LOG("replay: %ssvc 0x%02x msg 0x%04x (%d TLV bytes) -> %d", onData ? "data " : "", svc, id, t.n, r);
		n++;
	}
	fclose(f);
	LOG("replay: %d requests sent", n);
}
static void replay_release(void) {
	for (int s = 1; s < 256; s++) if (rp_cid[s]) { release_cid(s, rp_cid[s]); rp_cid[s] = 0; }
}

int main(int argc, char **argv) {
	const char *dev = "/dev/wwan0qmi0", *apn = NULL, *state = NULL;
	int port = 0x0e04 /* libqmi a2-mux-rmnet0 */, ctl_raw = 1, ctl_sync = 1, hold = 0, opt;
	while ((opt = getopt(argc, argv, "d:a:p:s:nqt:")) != -1) switch (opt) {
		case 'd': dev = optarg; break;
		case 'a': apn = optarg; break;
		case 'p': port = strtol(optarg, NULL, 0); break;
		case 's': state = optarg; break;
		case 'n': ctl_raw = 0; break;
		case 'q': ctl_sync = 0; break;
		case 't': hold = atoi(optarg); break;
		default: fprintf(stderr, "usage: %s -a APN [-d dev] [-p port] [-s state] [-n] [-q] [-t secs]\n", argv[0]); return 2;
	}
	if (!apn) { fprintf(stderr, "need -a APN\n"); return 2; }
	t0 = now(); setvbuf(stdout, NULL, _IOLBF, 0);
	signal(SIGTERM, on_sig); signal(SIGINT, on_sig); signal(SIGHUP, on_sig); signal(SIGPIPE, SIG_IGN);
	fd = open(dev, O_RDWR | O_NOCTTY);
	if (fd < 0) { LOG("open %s: %s", dev, strerror(errno)); return 1; }
	LOG("opened %s (apn=%s bind=0x%04x ctl_raw=%d)", dev, apn, port, ctl_raw);

	struct msg m; struct tlvbuf t; uint16_t l; const uint8_t *v; int r, rc = 1;
	uint8_t dms = 0, nas = 0, wds = 0, wda = 0; uint32_t pdh = 0; int started = 0;

	if (ctl_sync) {   /* releases every client the modem still holds (leaked CIDs wedged WDS before) */
		r = request(SVC_CTL, 0, 0x0027, NULL, &m, 10000);
		LOG("CTL sync -> %d", r);
		/* drain the sync indication */
		for (double e = now() + 1.0; now() < e;) if (read_msg(&m, 200) > 0 && !is_resp(&m)) log_indication(&m);
	}
	if (ctl_raw) {
		t.n = 0; tlv8(&t, 0x01, 0 /* no QoS header */); tlv16(&t, 0x10, 2 /* raw-ip */);
		r = request(SVC_CTL, 0, 0x0026, &t, &m, 10000);
		v = find_tlv(&m, 0x10, &l);
		LOG("CTL set data format raw-ip/no-qos -> %d (modem link proto %d)", r, v && l >= 2 ? rd16(v) : -1);
		if (r) goto out;
	}
	if (!(dms = alloc_cid(SVC_DMS)) || !(nas = alloc_cid(SVC_NAS)) || !(wds = alloc_cid(SVC_WDS))) goto out;
	if ((wda = alloc_cid(SVC_WDA))) {
		r = request(SVC_WDA, wda, 0x0021, NULL, &m, 10000);
		v = find_tlv(&m, 0x11, &l);
		LOG("WDA link layer protocol: %s (%d)", v && l >= 4 ? (rd32(v) == 2 ? "raw-ip" : rd32(v) == 1 ? "802-3" : "?") : "?", r);
	}

	r = request(SVC_DMS, dms, 0x002D, NULL, &m, 10000);
	v = find_tlv(&m, 0x01, &l);
	LOG("DMS operating mode: %d (%d)", v ? v[0] : -1, r);
	if (r || !v || v[0] != 0) {
		t.n = 0; tlv8(&t, 0x01, 0 /* online */);
		r = request(SVC_DMS, dms, 0x002E, &t, &m, 20000);
		LOG("DMS set operating mode online -> %d", r);
	}

	/* wait for registration + PS attach */
	int regd = 0;
	for (double e = now() + 120; now() < e && !stop_req;) {
		r = request(SVC_NAS, nas, 0x0024, NULL, &m, 10000);
		v = find_tlv(&m, 0x01, &l);
		if (!r && v && l >= 4) {
			static int last = -1; int cur = v[0] << 8 | v[2];
			if (cur != last) { LOG("NAS serving system: reg=%u cs=%u ps=%u net=%u", v[0], v[1], v[2], v[3]); last = cur; }
			if (v[0] == 1 && v[2] == 1) { regd = 1; break; }
		}
		sleep(2);
	}
	if (!regd) { LOG("not registered/attached"); goto out; }
	if (getenv("RX113_REPLAY")) replay(getenv("RX113_REPLAY"));

	if (port) {
		/* libqmi: TLV 0x01 guint16 SIO port. Right after attach the modem
		 * answered InvalidArgument (48); retry, then fall back to the
		 * default port (rmnet0 / DMUX channel 0) instead of failing. */
		for (int i = 0; i < 5 && !stop_req; i++) {
			if (i) sleep(3);
			t.n = 0; tlv16(&t, 0x01, port);
			r = request(SVC_WDS, wds, 0x0089, &t, &m, 10000);
			LOG("WDS bind data port 0x%04x (try %d) -> %d", port, i + 1, r);
			if (!r || r == 0x1a /* NoEffect */) break;
		}
		if (r && r != 0x1a) LOG("bind failed; continuing on the default data port");
	}
	t.n = 0; tlv8(&t, 0x01, 4);
	r = request(SVC_WDS, wds, 0x004D, &t, &m, 10000);
	LOG("WDS set IP family 4 -> %d", r);

	/* Bisect aid for the ModemManager path: RX113_MM_EXTRAS bitmask replays what
	 * MM 1.24 sends around Start Network. 1 = WDS Set Event Report (MM's TLV set),
	 * 2 = WDS Indication Register ext-IP-config after start, 4 = auth-pref none. */
	const char *xe = getenv("RX113_MM_EXTRAS");
	unsigned extras = xe ? (unsigned)strtoul(xe, NULL, 0) : 0;
	if (extras & 1) {
		static const uint8_t evt[] = { 0x1e, 0x1c, 0x1b, 0x1a, 0x19, 0x18, 0x17, 0x15, 0x14, 0x13, 0x12, 0x10 };
		t.n = 0;
		for (unsigned i = 0; i < sizeof evt; i++) tlv8(&t, evt[i], 1);
		r = request(SVC_WDS, wds, 0x0001, &t, &m, 5000);
		LOG("extras: WDS set event report (MM set) -> %d", r);
	}
	t.n = 0; tlv(&t, 0x14, apn, strlen(apn)); tlv8(&t, 0x19, 4);
	if (extras & 4) tlv8(&t, 0x16, 0);
	r = request(SVC_WDS, wds, 0x0020, &t, &m, 90000);
	if (r) {
		uint16_t cl; const uint8_t *ce = find_tlv(&m, 0x10, &cl), *ve = find_tlv(&m, 0x11, &cl);
		LOG("WDS start network FAILED qmi=%d end-reason=%d verbose=%d/%d", r, ce ? rd16(ce) : -1,
		    ve ? rd16(ve) : -1, ve ? rd16(ve + 2) : -1);
		goto out;
	}
	v = find_tlv(&m, 0x01, &l); pdh = v ? rd32(v) : 0; started = 1;
	LOG("WDS network started, handle %u", pdh);
	if (extras & 2) {
		t.n = 0; tlv8(&t, 0x12, 1);
		r = request(SVC_WDS, wds, 0x0003, &t, &m, 5000);
		LOG("extras: WDS indication register ext-ip-config -> %d", r);
	}

	t.n = 0; tlv32(&t, 0x10, 1u << 0 | 1u << 4 | 1u << 8 | 1u << 9 | 1u << 13 | 1u << 15);
	r = request(SVC_WDS, wds, 0x002D, &t, &m, 15000);
	uint32_t a = 0, g = 0, sn = 0, d1 = 0, d2 = 0, mtu = 0;
	if ((v = find_tlv(&m, 0x1E, &l)) && l >= 4) a = rd32(v);
	if ((v = find_tlv(&m, 0x20, &l)) && l >= 4) g = rd32(v);
	if ((v = find_tlv(&m, 0x21, &l)) && l >= 4) sn = rd32(v);
	if ((v = find_tlv(&m, 0x15, &l)) && l >= 4) d1 = rd32(v);
	if ((v = find_tlv(&m, 0x16, &l)) && l >= 4) d2 = rd32(v);
	if ((v = find_tlv(&m, 0x29, &l)) && l >= 4) mtu = rd32(v);
	int prefix = __builtin_popcount(sn);
	char sa[20], sg[20], s1[20], s2[20];
	LOG("WDS settings (%d): addr %s/%d gw %s dns %s %s mtu %u", r, ip4(a, sa), prefix, ip4(g, sg), ip4(d1, s1), ip4(d2, s2), mtu);
	if (!a) goto out;
	if (state) {
		FILE *f = fopen(state, "w");
		if (f) {
			fprintf(f, "A4=%s\nP4=%d\nG4=%s\nDNS1=%s\nDNS2=%s\nMT=%u\nPDH=%u\nPID=%d\n", sa, prefix, sg, s1, s2, mtu, pdh, getpid());
			fclose(f);
		}
	}
	LOG("UP: holding the QMI port and call (hold=%ds)", hold);
	if (getenv("RX113_POSTREPLAY")) { rp_data_wds = wds; replay(getenv("RX113_POSTREPLAY")); }

	double hold_end = hold ? now() + hold : 0, next_stat = now() + 30;
	while (!stop_req && (!hold || now() < hold_end)) {
		r = read_msg(&m, 1000);
		if (r < 0) { LOG("QMI port error while holding"); break; }
		if (r > 0 && !is_resp(&m)) log_indication(&m);
		if (now() >= next_stat) {
			next_stat = now() + 30;
			t.n = 0; tlv32(&t, 0x01, 1 | 2 | 4 | 8);
			if (!request(SVC_WDS, wds, 0x0024, &t, &m, 5000)) {
				uint32_t tx = (v = find_tlv(&m, 0x10, &l)) ? rd32(v) : 0, rx = (v = find_tlv(&m, 0x11, &l)) ? rd32(v) : 0;
				LOG("WDS stats: tx ok %u rx ok %u", tx, rx);
			}
		}
	}
	rc = stop_req == 2 ? 3 : 0;
	LOG("leaving hold (%s)", stop_req == 2 ? "network disconnected" : stop_req ? "signal" : "hold time over");
out:
	if (started) {
		t.n = 0; tlv32(&t, 0x01, pdh);
		r = request(SVC_WDS, wds, 0x0021, &t, &m, 15000);
		LOG("WDS stop network -> %d", r);
	}
	replay_release();
	release_cid(SVC_WDA, wda); release_cid(SVC_WDS, wds); release_cid(SVC_NAS, nas); release_cid(SVC_DMS, dms);
	if (state) unlink(state);
	close(fd);
	LOG("exit %d", rc);
	return rc;
}
