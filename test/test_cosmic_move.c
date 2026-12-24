#include "mango/layout/dwindle_cosmic.h"
#include "mango/layout/tab_shape.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static int fails, total;

/* dwindle.c is not linked into this harness */
DwindleNode *dwindle_new_leaf(Client *c) {
	DwindleNode *n = calloc(1, sizeof(*n));
	n->client = c;
	return n;
}
void dwindle_free_tree(DwindleNode *n) {
	if (!n)
		return;
	dwindle_free_tree(n->first);
	dwindle_free_tree(n->second);
	free(n);
}

/* ---- builders ---- */
static DwindleNode *L(long id) {
	DwindleNode *n = calloc(1, sizeof(*n));
	n->client = (Client *)id;
	return n;
}
static DwindleNode *grp(bool h, int n, DwindleNode **it, float first_ratio) {
	/* flat n-ary block, equal shares (or first_ratio when n == 2) */
	DwindleNode *top = NULL, *prev = NULL;
	for (int i = 0; i < n - 1; i++) {
		DwindleNode *s = calloc(1, sizeof(*s));
		s->is_split = true;
		s->split_h = h;
		s->split_locked = true;
		s->ratio = (n == 2 && first_ratio > 0) ? first_ratio : 1.0f / (n - i);
		s->first = it[i];
		it[i]->parent = s;
		if (it[i]->is_split && it[i]->split_h == h)
			it[i]->group_start = true;
		if (prev) {
			prev->second = s;
			s->parent = prev;
		} else
			top = s;
		prev = s;
	}
	prev->second = it[n - 1];
	it[n - 1]->parent = prev;
	if (it[n - 1]->is_split && it[n - 1]->split_h == h)
		it[n - 1]->group_start = true;
	return top;
}
static DwindleNode *R(int n, ...) {
	DwindleNode *it[16];
	va_list ap;
	va_start(ap, n);
	for (int i = 0; i < n; i++)
		it[i] = va_arg(ap, DwindleNode *);
	va_end(ap);
	return grp(true, n, it, 0);
}
static DwindleNode *C(int n, ...) {
	DwindleNode *it[16];
	va_list ap;
	va_start(ap, n);
	for (int i = 0; i < n; i++)
		it[i] = va_arg(ap, DwindleNode *);
	va_end(ap);
	return grp(false, n, it, 0);
}

/* ---- printer: R(...) side by side, C(...) top/bottom, nested kept ---- */
static void items(DwindleNode *nd, bool h, bool top, DwindleNode **out, int *n) {
	if (nd->is_split && nd->split_h == h && (top || !nd->group_start)) {
		items(nd->first, h, false, out, n);
		items(nd->second, h, false, out, n);
	} else
		out[(*n)++] = nd;
}
static void dump(DwindleNode *nd, char *buf) {
	if (!nd->is_split) {
		sprintf(buf + strlen(buf), "%ld", (long)nd->client);
		return;
	}
	DwindleNode *it[32];
	int n = 0;
	items(nd, nd->split_h, true, it, &n);
	strcat(buf, nd->split_h ? "R(" : "C(");
	for (int i = 0; i < n; i++) {
		if (i)
			strcat(buf, ",");
		dump(it[i], buf);
	}
	strcat(buf, ")");
}

static bool check_parents(DwindleNode *nd, DwindleNode *parent);

/* ---- mouse drops ---- */
static DwindleNode *drop(DwindleNode *t, const CosmicZone *z, long id) {
	DwindleNode *r =
		dwindle_cosmic_zone_preview(t, z, (Client *)id, 0, 0, 1600, 1000, 8, 8);
	dwindle_free_tree(t);
	return r;
}
/* the zone at x,y as text: "E<dir> <group>", "B<after> <group>" or the window */
static void expect_zone(DwindleNode *t, double x, double y,
						const CosmicZone *hover, const char *want,
						const char *shape) {
	CosmicZone z;
	char got[256] = "none", res[256] = "";
	if (dwindle_cosmic_zone(t, x, y, hover, &z)) {
		if (z.group && z.after >= 0)
			sprintf(got, "B%d ", z.after);
		else if (z.group)
			sprintf(got, "E%c ", "LRUD"[z.dir]);
		else
			got[0] = 0;
		dump(z.group ? z.group : z.leaf, got);
	}
	bool ok = strcmp(got, want) == 0;
	if (ok && shape) {
		DwindleNode *p =
			dwindle_cosmic_zone_preview(t, &z, (Client *)9, 0, 0, 1600, 1000, 8, 8);
		dump(p, res);
		ok = strcmp(res, shape) == 0;
		dwindle_free_tree(p);
	}
	total++;
	fails += !ok;
	printf("%s drop at %.0f,%.0f: %s -> %s (want %s -> %s)\n",
		   ok ? "ok  " : "FAIL", x, y, got, res, want, shape ? shape : "");
}
static void drop_tests(void) {
	/* R(1, C(2,3)) on 1600x1000 */
	DwindleNode *t = L(1);
	CosmicZone z = {.leaf = t, .after = -1, .dir = CD_RIGHT};
	t = drop(t, &z, 2);
	z = (CosmicZone){.leaf = t->second, .after = -1, .dir = CD_DOWN};
	t = drop(t, &z, 3);
	expect_zone(t, 5, 500, NULL, "EL R(1,C(2,3))", "R(9,1,C(2,3))");
	expect_zone(t, 1595, 500, NULL, "ER R(1,C(2,3))", "R(1,C(2,3),9)");
	expect_zone(t, 400, 5, NULL, "EU R(1,C(2,3))", "C(9,R(1,C(2,3)))");
	expect_zone(t, -50, 2000, NULL, "EL R(1,C(2,3))", NULL);
	expect_zone(t, 400, 2000, NULL, "ED R(1,C(2,3))", "C(R(1,C(2,3)),9)");
	expect_zone(t, 800, 500, NULL, "B0 R(1,C(2,3))", "R(1,9,C(2,3))");
	expect_zone(t, 830, 300, NULL, "EL C(2,3)", "R(1,R(9,C(2,3)))");
	expect_zone(t, 1200, 500, NULL, "B0 C(2,3)", "R(1,C(2,9,3))");
	expect_zone(t, 1200, 40, NULL, "EU C(2,3)", "R(1,C(9,2,3))");
	expect_zone(t, 1200, 250, NULL, "2", NULL);
	expect_zone(t, 400, 500, NULL, "1", NULL);
	/* the strip shown now is wider; a stale one changes nothing */
	expect_zone(t, 60, 500, NULL, "1", NULL);
	CosmicZone h = {.group = t, .after = -1, .dir = CD_LEFT};
	expect_zone(t, 60, 500, &h, "EL R(1,C(2,3))", NULL);
	h.group = (DwindleNode *)8;
	expect_zone(t, 60, 500, &h, "1", NULL);
	dwindle_free_tree(t);
	/* one window: no group, so no strips */
	t = L(1);
	t->slot_w = t->slot_h = 100;
	expect_zone(t, 1, 50, NULL, "1", NULL);
	dwindle_free_tree(t);
	expect_zone(NULL, 1, 1, NULL, "none", NULL);
}

/* ---- mouse drops on a strip ---- */
static double strip_px = 1;
static void expect_strip(DwindleNode *t, double x, double y, bool literal,
						 const CosmicZone *hover, const char *want,
						 const char *shape) {
	CosmicZone z;
	char got[256] = "none", res[256] = "";
	if (dwindle_cosmic_strip_zone(t, x, y, strip_px, hover, literal, &z)) {
		if (z.strip)
			sprintf(got, "S%d%s", z.after, z.last ? " last" : "");
		else if (z.group) {
			sprintf(got, z.after >= 0 ? "B%d " : "E%c ",
					z.after >= 0 ? z.after : "LRUD"[z.dir]);
			dump(z.group, got);
		} else {
			got[0] = 0;
			dump(z.leaf, got);
		}
	}
	bool ok = strcmp(got, want) == 0;
	if (ok && shape) {
		z.prop = 0.7f;
		DwindleNode *p = dwindle_cosmic_zone_tree(t, &z, (Client *)9);
		dump(p, res);
		ok = strcmp(res, shape) == 0 && check_parents(p, NULL);
		dwindle_free_tree(p);
	}
	total++;
	fails += !ok;
	printf("%s strip drop at %.0f,%.0f: %s -> %s (want %s -> %s)\n",
		   ok ? "ok  " : "FAIL", x, y, got, res, want, shape ? shape : "");
}
static void put(DwindleNode *n, int x, int w) {
	dwindle_cosmic_measure(n, x, 0, w, 1000, 8, 8);
	n->container_x = x;
	n->container_w = w;
}
static DwindleNode *pv_leaf(DwindleNode *n, long id) {
	if (!n->is_split)
		return n->client == (Client *)id ? n : NULL;
	DwindleNode *r = pv_leaf(n->first, id);
	return r ? r : pv_leaf(n->second, id);
}
static void strip_drop_tests(void) {
	/* columns 1 | 2/3 | 4, the last one runs off a 1600 px display */
	DwindleNode *c = C(2, L(2), L(3)), *a = L(1), *d = L(4);
	DwindleNode *t = R(3, a, c, d);
	put(a, 0, 600);
	put(c, 608, 600);
	put(d, 1216, 600);
	expect_strip(t, 300, 500, false, NULL, "1", NULL);
	expect_strip(t, 5, 500, false, NULL, "S-1", "R(9,1,C(2,3),4)");
	expect_strip(t, -90, 500, false, NULL, "S-1", "R(9,1,C(2,3),4)");
	expect_strip(t, 604, 500, false, NULL, "S0", "R(1,9,C(2,3),4)");
	/* the sides of a column are new columns, its ends are its own */
	expect_strip(t, 630, 300, false, NULL, "S0", "R(1,9,C(2,3),4)");
	expect_strip(t, 1190, 300, false, NULL, "S1", "R(1,C(2,3),9,4)");
	expect_strip(t, 900, 5, false, NULL, "EU C(2,3)", "R(1,C(9,2,3),4)");
	expect_strip(t, 900, 500, false, NULL, "B0 C(2,3)", "R(1,C(2,9,3),4)");
	expect_strip(t, 900, 995, false, NULL, "ED C(2,3)", "R(1,C(2,3,9),4)");
	expect_strip(t, 900, 200, false, NULL, "2", NULL);
	expect_strip(t, 1810, 500, false, NULL, "S2 last", "R(1,C(2,3),4,9)");
	/* literal rules: beside the column is a pair in its place */
	expect_strip(t, 630, 300, true, NULL, "EL C(2,3)", "R(1,R(9,C(2,3)),4)");
	/* the border shown now is wider */
	CosmicZone h = {.strip = true, .group = t, .after = 0};
	expect_strip(t, 575, 500, false, NULL, "1", NULL);
	expect_strip(t, 575, 500, false, &h, "S0", NULL);
	/* zoomed out to half, a strip is as thick on screen */
	strip_px = 2;
	expect_strip(t, 580, 500, false, NULL, "S0", NULL);
	strip_px = 1;
	expect_strip(t, 580, 500, false, NULL, "1", NULL);
	/* the side of a lone column, and stacking onto it */
	CosmicZone z = {.strip = true, .leaf = d, .after = -1, .dir = CD_LEFT, .prop = 0.7f};
	DwindleNode *p = dwindle_cosmic_zone_tree(t, &z, (Client *)9);
	char buf[256] = "";
	dump(p, buf);
	bool ok = strcmp(buf, "R(1,C(2,3),9,4)") == 0 &&
			  fabsf(pv_leaf(p, 9)->strip_prop - 0.7f) < 0.001f;
	dwindle_free_tree(p);
	z = (CosmicZone){.leaf = d, .after = -1, .dir = CD_UP, .prop = 0.7f};
	p = dwindle_cosmic_zone_tree(t, &z, (Client *)9);
	buf[0] = 0;
	dump(p, buf);
	ok = ok && strcmp(buf, "R(1,C(2,3),C(9,4))") == 0 && pv_leaf(p, 9)->strip_prop == 0;
	dwindle_free_tree(p);
	total++;
	fails += !ok;
	printf("%s beside and onto a lone column\n", ok ? "ok  " : "FAIL");
	dwindle_free_tree(t);
	/* a strip of one column */
	t = C(2, L(1), L(2));
	put(t, 0, 600);
	expect_strip(t, 5, 300, false, NULL, "S-1", "R(9,C(1,2))");
	expect_strip(t, 595, 300, false, NULL, "S0 last", "R(C(1,2),9)");
	dwindle_free_tree(t);
	t = dwindle_cosmic_zone_tree(NULL, &z, (Client *)9);
	total++;
	fails += !(t && !t->is_split);
	dwindle_free_tree(t);
}

static bool is_stack(const Client *c) { return (long)c >= 100; }
static const CosmicOps ops = {.is_stack = is_stack};

static bool check_parents(DwindleNode *nd, DwindleNode *parent) {
	if (!nd)
		return true;
	if (nd->parent != parent)
		return false;
	if (!nd->is_split)
		return true;
	return check_parents(nd->first, nd) && check_parents(nd->second, nd);
}

static DwindleNode *find(DwindleNode *nd, long id) {
	if (!nd->is_split)
		return (long)nd->client == id ? nd : NULL;
	DwindleNode *r = find(nd->first, id);
	return r ? r : find(nd->second, id);
}

static void expect_o(const char *name, DwindleNode *root, long id, CosmicDir d,
					 CosmicMoveKind kind, const char *want, const CosmicOps *o) {
	total++;
	DwindleNode *node = find(root, id);
	CosmicMoveResult r = dwindle_cosmic_move(&root, node, d, o);
	char buf[256] = "";
	dump(root, buf);
	bool ok = r.kind == kind && strcmp(buf, want) == 0 &&
			  check_parents(root, NULL);
	if (!ok) {
		fails++;
		printf("FAIL %s: kind=%d want=%d tree=%s want=%s parents_ok=%d\n", name,
			   r.kind, kind, buf, want, check_parents(root, NULL));
	} else
		printf("ok   %s -> %s\n", name, buf);
}

static void expect(const char *name, DwindleNode *root, long id, CosmicDir d,
				   CosmicMoveKind kind, const char *want) {
	expect_o(name, root, id, d, kind, want, &ops);
}


/* dry run: ids of the windows the move would group `id` with, sorted, "-" none */
static void expect_pv(const char *name, DwindleNode *root, long id, CosmicDir d,
					  const char *want) {
	total++;
	Client *out[16];
	char before[256] = "", after[256] = "", buf[64] = "";
	dump(root, before);
	int n = dwindle_cosmic_preview(root, (Client *)id, d, &ops, out, 16);
	for (int i = 0; i < n; i++)
		sprintf(buf + strlen(buf), i ? ",%ld" : "%ld", (long)out[i]);
	if (!n)
		strcpy(buf, "-");
	dump(root, after);
	if (strcmp(buf, want) || strcmp(before, after) || !check_parents(root, NULL)) {
		fails++;
		printf("FAIL preview %s: got %s want %s (tree %s -> %s)\n", name, buf,
			   want, before, after);
	} else
		printf("ok   preview %s -> %s\n", name, buf);
}

static uint32_t lab(const Client *c) { return (uint32_t)(long)c; }
/* stack of ids 101/102: two tabs; every other window is plain */
static int stack_of(Client *c, Client **out, int cap, const TsNode **shape) {
	(void)cap;
	*shape = NULL;
	if ((long)c == 101 || (long)c == 102) {
		out[0] = (Client *)101;
		out[1] = (Client *)102;
		return 2;
	}
	return 0;
}

int main(void) {
	/* swap with the only neighbour */
	expect("swap right", R(2, L(1), L(2)), 1, CD_RIGHT, CM_DONE, "R(2,1)");
	expect("swap left", R(2, L(1), L(2)), 2, CD_LEFT, CM_DONE, "R(2,1)");
	/* fork with the neighbour (3 children) */
	expect("fork right", R(3, L(1), L(2), L(3)), 1, CD_RIGHT, CM_DONE,
		   "R(R(1,2),3)");
	expect("fork left", R(3, L(1), L(2), L(3)), 3, CD_LEFT, CM_DONE,
		   "R(1,R(2,3))");
	/* pop out of a column (perpendicular) */
	expect("pop out right", C(2, L(1), L(2)), 2, CD_RIGHT, CM_DONE, "R(1,2)");
	expect("pop out left", C(2, L(1), L(2)), 2, CD_LEFT, CM_DONE, "R(2,1)");
	expect("pop out of row up", R(2, L(1), L(2)), 2, CD_UP, CM_DONE, "C(2,1)");
	expect("pop out of 3-col", C(3, L(1), L(2), L(3)), 2, CD_RIGHT, CM_DONE,
		   "R(C(1,3),2)");
	/* pop out inside a bigger row stays a nested group */
	expect("pop out nested", R(2, C(2, L(1), L(2)), L(3)), 1, CD_RIGHT, CM_DONE,
		   "R(R(2,1),3)");
	/* enter a neighbouring group */
	expect("enter col, even -> middle", R(2, L(1), C(2, L(2), L(3))), 1,
		   CD_RIGHT, CM_DONE, "C(2,1,3)");
	expect("enter col, odd -> fork mid", R(2, L(1), C(3, L(2), L(3), L(4))), 1,
		   CD_RIGHT, CM_DONE, "C(2,R(1,3),4)");
	expect("enter row from left side -> front", R(2, L(1), R(2, L(2), L(3))), 1,
		   CD_RIGHT, CM_DONE, "R(1,2,3)");
	expect("enter row going left -> end", R(2, R(2, L(2), L(3)), L(1)), 1,
		   CD_LEFT, CM_DONE, "R(2,3,1)");
	expect("enter row going down, even -> middle", C(2, L(1), R(2, L(2), L(3))),
		   1, CD_DOWN, CM_DONE, "R(2,1,3)");
	/* walking up and out of a nested group */
	expect("exit nested group right", R(2, R(2, L(2), L(1)), L(3)), 1, CD_RIGHT,
		   CM_DONE, "R(2,1,3)");
	expect("exit nested group left", R(2, L(3), R(2, L(1), L(2))), 1, CD_LEFT,
		   CM_DONE, "R(3,1,2)");
	/* tab stacks */
	expect("join stack", R(2, L(1), L(101)), 1, CD_RIGHT, CM_JOIN_STACK, "101");
	expect("stack does not join stack", R(2, L(101), L(102)), 101, CD_RIGHT,
		   CM_DONE, "R(102,101)");
	/* root: hand off to the monitor logic */
	expect("further, edge of row", R(2, L(1), L(2)), 2, CD_RIGHT, CM_FURTHER,
		   "R(1,2)");
	expect("further, single window", L(1), 1, CD_LEFT, CM_FURTHER, "1");

	/* sizes */
	{
		total++;
		DwindleNode *it[2] = {L(1), L(2)};
		DwindleNode *root = grp(true, 2, it, 0.3f);
		dwindle_cosmic_move(&root, find(root, 1), CD_RIGHT, &ops);
		/* window 1 keeps its 30% share, so it now ends up at 70% on the right */
		if (fabsf(root->ratio - 0.7f) > 0.001f) {
			fails++;
			printf("FAIL swap keeps sizes: ratio=%f\n", root->ratio);
		} else
			printf("ok   swap keeps sizes (ratio %.2f)\n", root->ratio);
	}
	{
		total++;
		DwindleNode *root = R(3, L(1), L(2), L(3));
		dwindle_cosmic_move(&root, find(root, 1), CD_RIGHT, &ops);
		/* R(R(1,2),3): 2 and 3 were 1/3 each => after removing 1, 50/50 */
		if (fabsf(root->ratio - 0.5f) > 0.001f) {
			fails++;
			printf("FAIL fork sizes: ratio=%f\n", root->ratio);
		} else
			printf("ok   fork sizes (outer ratio %.2f)\n", root->ratio);
	}

	/* split a window out of a stack */
	{
		total++;
		DwindleNode *root = R(2, L(101), L(5));
		DwindleNode *nl = L(7);
		dwindle_cosmic_split_out(&root, find(root, 101), nl, CD_DOWN, &ops);
		char buf[128] = "";
		dump(root, buf);
		if (strcmp(buf, "R(C(101,7),5)") || !check_parents(root, NULL)) {
			fails++;
			printf("FAIL split out: %s\n", buf);
		} else
			printf("ok   split out down -> %s\n", buf);
	}

	/* a window arriving from another output */
	{
		struct { const char *name; DwindleNode *root; CosmicDir d; const char *want; } t[] = {
			{"edge: from left, root row", R(2, L(1), R(2, L(2), L(3))), CD_RIGHT, "R(9,1,R(2,3))"},
			{"edge: from right, root row", R(2, L(1), R(2, L(2), L(3))), CD_LEFT, "R(1,R(2,3),9)"},
			{"edge: from left, root column wraps", C(2, L(1), L(2)), CD_RIGHT, "R(9,C(1,2))"},
			{"edge: from above, root column", C(2, L(1), L(2)), CD_DOWN, "C(9,1,2)"},
			{"edge: single window", L(1), CD_RIGHT, "R(9,1)"},
			{"edge: single window from right", L(1), CD_LEFT, "R(1,9)"},
		};
		for (unsigned i = 0; i < sizeof t / sizeof *t; i++) {
			total++;
			DwindleNode *root = t[i].root;
			bool ok = dwindle_cosmic_insert_edge(&root, L(9), t[i].d);
			char buf[128] = "";
			dump(root, buf);
			if (!ok || strcmp(buf, t[i].want) || !check_parents(root, NULL)) {
				fails++;
				printf("FAIL %s: %s want %s\n", t[i].name, buf, t[i].want);
			} else
				printf("ok   %s -> %s\n", t[i].name, buf);
		}
		total++;
		DwindleNode *root = R(2, L(1), R(2, L(2), L(3)));
		dwindle_cosmic_insert_edge(&root, L(9), CD_RIGHT);
		DwindleNode *d9 = find(root, 9), *top = root;
		/* equal share for the newcomer: 1/3 of the row */
		if (fabsf(top->ratio - 0.3333f) > 0.01f || d9->parent != top) {
			fails++;
			printf("FAIL edge share: ratio=%f\n", top->ratio);
		} else
			printf("ok   edge insert gets an equal share (%.2f)\n", top->ratio);
	}

	/* ---- group selection helpers ---- */
	{
		DwindleNode *root = R(2, L(1), C(2, L(2), L(3)));
		DwindleNode *l3 = find(root, 3), *l1 = find(root, 1);
		DwindleNode *g1 = dwindle_cosmic_group_up(l3);
		DwindleNode *g2 = g1 ? dwindle_cosmic_group_up(g1) : NULL;
		DwindleNode *g3 = g2 ? dwindle_cosmic_group_up(g2) : NULL;
		Client *cl[8];
		int n = g1 ? dwindle_cosmic_leaf_clients(g1, cl, 8) : 0;
		total++;
		if (g1 && g1->is_split && !g1->split_h && g2 == root && !g3 &&
			dwindle_cosmic_group_up(l1) == root &&
			dwindle_cosmic_leaf_count(g1) == 2 &&
			dwindle_cosmic_leaf_count(root) == 3 && n == 2 &&
			(long)cl[0] == 2 && (long)cl[1] == 3)
			printf("ok   group_up walks leaf -> group -> root -> NULL\n");
		else {
			fails++;
			printf("FAIL group_up/leaf helpers\n");
		}
		total++;
		if (!dwindle_cosmic_group_up(L(1)))
			printf("ok   a lone root leaf has no group\n");
		else {
			fails++;
			printf("FAIL lone leaf group\n");
		}
	}
	/* a column moved into a neighbouring column nests there, and a second move
	 * takes it out again (the bug: it melted in and the next move jumped to
	 * the other output) */
	{
		DwindleNode *root = R(2, C(3, L(1), L(2), L(3)), C(2, L(4), L(5)));
		static const char *want[] = {"C(4,C(1,2,3),5)", "R(C(4,5),C(1,2,3))"};
		CosmicMoveKind kinds[] = {CM_DONE, CM_DONE};
		for (int i = 0; i < 2; i++) {
			total++;
			DwindleNode *g = dwindle_cosmic_group_up(find(root, 1));
			int cnt = dwindle_cosmic_leaf_count(g);
			CosmicMoveResult r = dwindle_cosmic_move(&root, g, CD_RIGHT, &ops);
			char buf[128] = "";
			dump(root, buf);
			DwindleNode *g2 = dwindle_cosmic_group_up(find(root, 1));
			if (r.kind != kinds[i] || strcmp(buf, want[i]) || cnt != 3 ||
				dwindle_cosmic_leaf_count(g2) != 3 || !check_parents(root, NULL)) {
				fails++;
				printf("FAIL column nests (step %d): kind=%d tree=%s want=%s regroup=%d\n", i, r.kind, buf, want[i], dwindle_cosmic_leaf_count(g2));
			} else
				printf("ok   column move %d keeps it a group of 3 -> %s\n", i + 1, buf);
		}
	}
	/* moving a selected group as one node */
	{
		struct { const char *name; DwindleNode *root; long leaf; CosmicDir d;
				 const char *want; } t[] = {
			{"group moves left past a window", R(2, L(1), C(2, L(2), L(3))), 3, CD_LEFT, "R(C(2,3),1)"},
			{"group swaps right", R(2, C(2, L(1), L(2)), L(3)), 1, CD_RIGHT, "R(3,C(1,2))"},
			{"group forks with its neighbour, order kept", R(3, L(1), L(2), C(2, L(3), L(4))), 3, CD_LEFT, "R(1,R(2,C(3,4)))"},
		};
		for (unsigned i = 0; i < sizeof t / sizeof *t; i++) {
			total++;
			DwindleNode *root = t[i].root;
			DwindleNode *g = dwindle_cosmic_group_up(find(root, t[i].leaf));
			CosmicMoveResult r = dwindle_cosmic_move(&root, g, t[i].d, &ops);
			char buf[128] = "";
			dump(root, buf);
			if (r.kind != CM_DONE || strcmp(buf, t[i].want) ||
				!check_parents(root, NULL)) {
				fails++;
				printf("FAIL %s: kind=%d tree=%s want=%s\n", t[i].name, r.kind, buf, t[i].want);
			} else
				printf("ok   %s -> %s\n", t[i].name, buf);
		}
	}

	/* ---- remembered shape <-> tree ---- */
	{
		struct { const char *name; DwindleNode *root; const char *shape; const char *back; } t[] = {
			{"row of a column and a window", R(2, C(2, L(1), L(2)), L(3)), "T(C(1,2),3)", "R(C(1,2),3)"},
			{"column of two rows", C(2, R(2, L(1), L(2)), R(2, L(3), L(4))), "T(R(1,2),R(3,4))", "C(R(1,2),R(3,4))"},
			{"nested groups", R(3, L(1), C(2, L(2), R(2, L(3), L(4))), L(5)), "T(1,C(2,R(3,4)),5)", "R(1,C(2,R(3,4)),5)"},
			{"with a tab stack (members 101 and 102)", R(2, L(101), L(3)), "T(T(101,102),3)", "R(R(101,102),3)"},
		};
		for (unsigned i = 0; i < sizeof t / sizeof *t; i++) {
			total++;
			DwindleNode *root = t[i].root;
			TsNode *sh = dwindle_cosmic_to_shape(root, stack_of);
			char sb[128] = "", db[128] = "";
			DwindleNode *back = sh ? dwindle_cosmic_from_shape(sh) : NULL;
			if (sh)
				ts_format(sh, sb, sizeof sb, lab);
			if (back)
				dump(back, db);
			if (strcmp(sb, t[i].shape) || strcmp(db, t[i].back) ||
				!check_parents(back, NULL)) {
				fails++;
				printf("FAIL shape %s: %s / %s want %s / %s\n", t[i].name, sb, db,
					   t[i].shape, t[i].back);
			} else
				printf("ok   shape %s: %s -> %s\n", t[i].name, sb, db);
		}
		/* the sizes survive the round trip */
		total++;
		DwindleNode *it[3] = {L(1), L(2), L(3)};
		DwindleNode *root = grp(true, 3, it, 0);
		root->ratio = 0.5f; /* first item 50%, the other two share the rest */
		TsNode *sh = dwindle_cosmic_to_shape(root, stack_of);
		DwindleNode *back = dwindle_cosmic_from_shape(sh);
		if (sh && back && fabsf(back->ratio - 0.5f) < 0.001f)
			printf("ok   shape keeps sizes (first ratio %.2f)\n", back->ratio);
		else {
			fails++;
			printf("FAIL shape sizes: %f\n", back ? back->ratio : -1.0f);
		}
	}

	/* ---- cosmic_scroller: the root row is a strip --------------------- */
	{
		const CosmicOps list = {is_stack, true, false};
		const CosmicOps lit = {is_stack, true, true};
#define S(n, r, id, d, k, w) expect_o("strip list: " n, r, id, d, k, w, &list)
#define SL(n, r, id, d, k, w) expect_o("strip literal: " n, r, id, d, k, w, &lit)
		/* reordering works however many columns there are */
		S("swap with 3 columns", R(3, L(1), L(2), L(3)), 1, CD_RIGHT, CM_DONE, "R(2,1,3)");
		S("swap leftwards", R(3, L(1), L(2), L(3)), 3, CD_LEFT, CM_DONE, "R(1,3,2)");
		SL("literal forks instead", R(3, L(1), L(2), L(3)), 1, CD_RIGHT, CM_DONE, "R(R(1,2),3)");
		/* Up/Down on a column of the strip hands off to the monitor logic */
		S("up stacks onto the left column", R(3, L(1), L(2), L(3)), 2, CD_UP, CM_DONE, "R(C(2,1),3)");
		S("down stacks under the left column", R(3, L(1), L(2), L(3)), 2, CD_DOWN, CM_DONE, "R(C(1,2),3)");
		S("first column stacks onto the right one", R(3, L(1), L(2), L(3)), 1, CD_UP, CM_DONE, "R(C(1,2),3)");
		S("up onto a multi-window column goes on top", R(2, C(2, L(1), L(4)), L(2)), 2, CD_UP, CM_DONE, "C(2,1,4)");
		S("two columns: same as COSMIC's wrap", R(2, L(1), L(2)), 2, CD_UP, CM_DONE, "C(2,1)");
		S("a column of several windows hands off", R(2, C(2, L(1), L(4)), L(2)), 1, CD_UP, CM_FURTHER, "R(C(1,4),2)");
		SL("literal wraps the strip", R(3, L(1), L(2), L(3)), 2, CD_UP, CM_DONE, "C(2,R(1,3))");
		/* expelling from a column makes a new column */
		S("expel right", R(2, C(2, L(1), L(2)), L(3)), 1, CD_RIGHT, CM_DONE, "R(2,1,3)");
		S("expel left", R(2, L(3), C(2, L(1), L(2))), 2, CD_LEFT, CM_DONE, "R(3,2,1)");
		S("expel from a 3-window column", R(2, C(3, L(1), L(2), L(4)), L(3)), 2, CD_RIGHT, CM_DONE, "R(C(1,4),2,3)");
		SL("literal expel nests", R(2, C(2, L(1), L(2)), L(3)), 1, CD_RIGHT, CM_DONE, "R(R(2,1),3)");
		/* consuming into the neighbouring column, in the middle */
		S("consume with 3 columns", R(3, L(1), C(2, L(2), L(4)), L(3)), 1, CD_RIGHT, CM_DONE, "R(C(2,1,4),3)");
		SL("literal forks with 3 columns", R(3, L(1), C(2, L(2), L(4)), L(3)), 1, CD_RIGHT, CM_DONE, "R(R(1,C(2,4)),3)");
		/* tab stacks */
		S("join a stack with 3 columns", R(3, L(1), L(101), L(3)), 1, CD_RIGHT, CM_JOIN_STACK, "R(101,3)");
		/* edges and singles */
		S("edge of the strip", R(2, L(1), L(2)), 2, CD_RIGHT, CM_FURTHER, "R(1,2)");
		S("single column, expel right", C(2, L(1), L(2)), 2, CD_RIGHT, CM_DONE, "R(1,2)");
		S("single column, up at top", C(2, L(1), L(2)), 1, CD_UP, CM_FURTHER, "C(1,2)");
		S("inside a column: reorder", R(2, C(3, L(1), L(2), L(4)), L(3)), 1, CD_DOWN, CM_DONE, "R(C(C(1,2),4),3)");
#undef S
#undef SL
		/* strip item helpers */
		{
			total++;
			DwindleNode *root = R(2, C(2, L(1), L(2)), L(3));
			DwindleNode *it[8];
			int n = dwindle_cosmic_strip_items(root, it, 8);
			DwindleNode *of2 = dwindle_cosmic_strip_item_of(root, find(root, 2));
			char b1[64] = "", b2[64] = "";
			if (of2) dump(of2, b2);
			for (int i = 0; i < n; i++) dump(it[i], b1);
			if (n != 2 || strcmp(b2, "C(1,2)") || strcmp(b1, "C(1,2)3")) {
				fails++;
				printf("FAIL strip items: n=%d items=%s item_of(2)=%s\n", n, b1, b2);
			} else
				printf("ok   strip items and item_of (%s | %s)\n", b1, b2);
		}
		struct { const char *name; DwindleNode *root; long after; const char *want; } ins[] = {
			{"insert after middle", R(3, L(1), L(2), L(3)), 2, "R(1,2,9,3)"},
			{"insert after last", R(2, L(1), L(2)), 2, "R(1,2,9)"},
			{"insert after a window inside a column", R(2, C(2, L(1), L(2)), L(3)), 2, "R(C(1,2),9,3)"},
			{"insert next to a single column", C(2, L(1), L(2)), 1, "R(C(1,2),9)"},
			{"insert next to a single window", L(1), 1, "R(1,9)"},
		};
		for (unsigned i = 0; i < sizeof ins / sizeof *ins; i++) {
			total++;
			DwindleNode *root = ins[i].root;
			bool ok = dwindle_cosmic_strip_insert_after(&root, find(root, ins[i].after), L(9));
			char buf[128] = "";
			dump(root, buf);
			if (!ok || strcmp(buf, ins[i].want) || !check_parents(root, NULL)) {
				fails++;
				printf("FAIL %s: %s want %s\n", ins[i].name, buf, ins[i].want);
			} else
				printf("ok   %s -> %s\n", ins[i].name, buf);
		}
	}

	/* tab leaving a stack on a strip */
	{
		struct { const char *name; const CosmicOps *o; CosmicDir d; const char *want; } t[] = {
			{"strip list: tab out right is a new column", &(const CosmicOps){is_stack, true, false}, CD_RIGHT, "R(101,7,5)"},
			{"strip literal: tab out right nests", &(const CosmicOps){is_stack, true, true}, CD_RIGHT, "R(R(101,7),5)"},
			{"strip list: tab out down stacks", &(const CosmicOps){is_stack, true, false}, CD_DOWN, "R(C(101,7),5)"},
		};
		for (unsigned i = 0; i < sizeof t / sizeof *t; i++) {
			total++;
			DwindleNode *root = R(2, L(101), L(5));
			dwindle_cosmic_split_out(&root, find(root, 101), L(7), t[i].d, t[i].o);
			char buf[128] = "";
			dump(root, buf);
			if (strcmp(buf, t[i].want) || !check_parents(root, NULL)) {
				fails++;
				printf("FAIL %s: %s want %s\n", t[i].name, buf, t[i].want);
			} else
				printf("ok   %s -> %s\n", t[i].name, buf);
		}
		/* arrival on a strip */
		total++;
		DwindleNode *root = R(2, L(1), L(2));
		dwindle_cosmic_arrive(&root, L(9), CD_DOWN, true);
		char buf[128] = "";
		dump(root, buf);
		if (strcmp(buf, "R(1,2,9)")) {
			fails++;
			printf("FAIL strip arrival from above: %s\n", buf);
		} else
			printf("ok   strip arrival from above -> %s\n", buf);
	}

	/* dry run (outlines for move mode) */
	expect_pv("fork right", R(3, L(1), L(2), L(3)), 2, CD_RIGHT, "3");
	expect_pv("fork left", R(3, L(1), L(2), L(3)), 2, CD_LEFT, "1");
	expect_pv("swap of two is no group", R(2, L(1), L(2)), 1, CD_RIGHT, "-");
	expect_pv("pop out of two is no group", C(2, L(1), L(2)), 2, CD_RIGHT, "-");
		expect_pv("reorient in place, up", R(2, R(2, L(1), L(2)), L(3)), 2, CD_UP,
			  "1,2");
	expect_pv("reorient in place, down", R(2, R(2, L(1), L(2)), L(3)), 2,
			  CD_DOWN, "1,2");
	expect_pv("into the outer group = everything", R(2, R(2, L(1), L(2)), L(3)), 2,
			  CD_RIGHT, "-");
	expect_pv("join a column of two", R(2, L(1), C(2, L(2), L(3))), 1, CD_RIGHT,
			  "-");
	expect_pv("join a column in a bigger tree",
			  R(2, L(4), R(2, L(1), C(2, L(2), L(3)))), 1, CD_RIGHT, "2,3");
	expect_pv("edge of the tree", R(2, L(1), L(2)), 2, CD_RIGHT, "-");
	expect_pv("into a tab group", R(3, L(1), L(2), L(101)), 2, CD_RIGHT, "101");

	drop_tests();
	strip_drop_tests();

	printf("\n%d/%d passed\n", total - fails, total);
	return fails != 0;
}
