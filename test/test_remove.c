/* Tests the real dwindle_remove from src/layout/dwindle.c: that code is cut out
 * of the file at build time (see test/run-tests.sh) and compiled here. */
#include "mango/layout/dwindle.h"
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct { bool dwindle_manual_split, dwindle_preserve_split, dwindle_smart_split; } config;

#include "dwindle_extract.inc"

static DwindleNode *L(long id) { DwindleNode *n = calloc(1, sizeof(*n)); n->client = (Client *)id; return n; }
static DwindleNode *grp(bool h, int n, DwindleNode **it, bool nested_flag) {
	DwindleNode *top = NULL, *prev = NULL;
	for (int i = 0; i < n - 1; i++) {
		DwindleNode *s = calloc(1, sizeof(*s));
		s->is_split = true; s->split_h = h; s->split_locked = true;
		s->ratio = 1.0f / (n - i);
		s->first = it[i]; it[i]->parent = s;
		if (nested_flag && it[i]->is_split && it[i]->split_h == h) it[i]->group_start = true;
		if (prev) { prev->second = s; s->parent = prev; } else top = s;
		prev = s;
	}
	prev->second = it[n - 1]; it[n - 1]->parent = prev;
	if (nested_flag && it[n - 1]->is_split && it[n - 1]->split_h == h) it[n - 1]->group_start = true;
	return top;
}
static DwindleNode *R(bool flag, int n, ...) { DwindleNode *it[8]; va_list ap; va_start(ap, n); for (int i = 0; i < n; i++) it[i] = va_arg(ap, DwindleNode *); va_end(ap); return grp(true, n, it, flag); }
static DwindleNode *C(int n, ...) { DwindleNode *it[8]; va_list ap; va_start(ap, n); for (int i = 0; i < n; i++) it[i] = va_arg(ap, DwindleNode *); va_end(ap); return grp(false, n, it, true); }

static void items(DwindleNode *nd, bool h, bool top, DwindleNode **out, int *n) {
	if (nd->is_split && nd->split_h == h && (top || !nd->group_start)) { items(nd->first, h, false, out, n); items(nd->second, h, false, out, n); }
	else out[(*n)++] = nd;
}
static void dump(DwindleNode *nd, char *buf) {
	if (!nd->is_split) { sprintf(buf + strlen(buf), "%ld", (long)nd->client); return; }
	DwindleNode *it[32]; int n = 0; items(nd, nd->split_h, true, it, &n);
	strcat(buf, nd->split_h ? "R(" : "C(");
	for (int i = 0; i < n; i++) { if (i) strcat(buf, ","); dump(it[i], buf); }
	strcat(buf, ")");
}
static int fails, total;
static void check(const char *name, bool ok, const char *detail) { total++; if (!ok) { fails++; printf("FAIL %s: %s\n", name, detail); } else printf("ok   %s (%s)\n", name, detail); }

int main(void) {
	config.dwindle_manual_split = true;
	char buf[128], d[160];

	/* 1. lifted sibling of a different direction stays a nested group */
	{ DwindleNode *root = R(false, 2, L(1), C(2, L(9), R(false, 2, L(2), L(3))));
	  dwindle_remove(&root, (Client *)9L);
	  buf[0] = 0; dump(root, buf);
	  check("lifted group stays nested", !strcmp(buf, "R(1,R(2,3))"), buf); }

	/* 2. flat continuation is untouched (same as stock) */
	{ DwindleNode *root = R(false, 3, L(1), L(2), L(3));
	  dwindle_remove(&root, (Client *)1L);
	  buf[0] = 0; dump(root, buf);
	  snprintf(d, sizeof d, "%s ratio %.2f", buf, root->ratio);
	  check("flat row stays flat", !strcmp(buf, "R(2,3)") && fabsf(root->ratio - 0.5f) < 0.01f, d); }

	/* 3. nested group: freed space stays inside it, outer ratio untouched */
	{ DwindleNode *root = R(true, 2, L(1), R(true, 3, L(2), L(3), L(4)));
	  dwindle_remove(&root, (Client *)2L);
	  buf[0] = 0; dump(root, buf);
	  snprintf(d, sizeof d, "%s outer ratio %.2f", buf, root->ratio);
	  check("nested group keeps outer size", !strcmp(buf, "R(1,R(3,4))") && fabsf(root->ratio - 0.5f) < 0.01f, d); }

	/* 4. same tree without the flag: stock redistribution still crosses */
	{ DwindleNode *root = R(false, 2, L(1), R(false, 3, L(2), L(3), L(4)));
	  dwindle_remove(&root, (Client *)2L);
	  buf[0] = 0; dump(root, buf);
	  snprintf(d, sizeof d, "%s outer ratio %.2f", buf, root->ratio);
	  check("stock (no flag) unchanged", !strcmp(buf, "R(1,3,4)") && fabsf(root->ratio - 0.6f) < 0.02f, d); }

	printf("\n%d/%d passed\n", total - fails, total);
	return fails != 0;
}
