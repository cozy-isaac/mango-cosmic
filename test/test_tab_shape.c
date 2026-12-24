/* Unit tests for the remembered tab-stack shape (src/layout/tab_shape.c). */
#include "mango/layout/tab_shape.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int fails, total;

static Client *W(long id) { return (Client *)id; }
static uint32_t label(const Client *c) { return (uint32_t)(long)c; }
static TsNode *L(long id) { return ts_new_leaf(W(id)); }
static TsNode *G(TsKind k, int n, ...) {
	TsNode *g = ts_new_group(k);
	va_list ap;
	va_start(ap, n);
	for (int i = 0; i < n; i++)
		ts_add(g, va_arg(ap, TsNode *), 0);
	va_end(ap);
	return g;
}
#define T(...) G(TS_T, __VA_ARGS__)
#define Ct(...) G(TS_C, __VA_ARGS__)
#define Rt(...) G(TS_R, __VA_ARGS__)

static bool parents_ok(const TsNode *x, const TsNode *p) {
	if (x->parent != p)
		return false;
	for (int i = 0; i < x->n; i++)
		if (!parents_ok(x->kid[i], x))
			return false;
	return true;
}

static void check(const char *name, TsNode *root, const char *want) {
	total++;
	char buf[256];
	ts_format(root, buf, sizeof buf, label);
	if (strcmp(buf, want) || !parents_ok(root, NULL)) {
		fails++;
		printf("FAIL %s: got %s want %s\n", name, buf, want);
	} else
		printf("ok   %s -> %s\n", name, buf);
}

static void mv(TsNode *root, long id, bool fwd, TsMoveResult want, const char *name,
			   const char *tree) {
	TsMoveResult r = ts_move(root, W(id), fwd);
	total++;
	if (r != want) {
		fails++;
		printf("FAIL %s: result %d want %d\n", name, r, want);
		return;
	}
	check(name, root, tree);
}

int main(void) {
	/* the first progression: a column inside a tab stack */
	{
		TsNode *r = T(2, Ct(2, L(1), L(2)), L(3)); /* T(C(a,b),c) */
		mv(r, 1, true, TS_MOVED, "a right: stays in its column", "T(C(2,1),3)");
		mv(r, 1, true, TS_MOVED, "a right again: leaves, the column dissolves", "T(2,3,1)");
		mv(r, 1, true, TS_AT_END, "a at the end: caller pops it out", "T(2,3,1)");
		mv(r, 1, false, TS_MOVED, "a left", "T(2,1,3)");
		mv(r, 1, false, TS_MOVED, "a left again: stays out (no group of one)", "T(1,2,3)");
		ts_free(r);
	}
	/* the second: windows moving between inner stacks */
	{
		TsNode *r = T(2, T(3, L(1), L(2), L(3)), T(2, L(4), L(5)));
		mv(r, 2, true, TS_MOVED, "b right inside its stack", "T(T(1,3,2),T(4,5))");
		mv(r, 2, true, TS_MOVED, "b right: leaves and enters the next stack", "T(T(1,3),T(4,2,5))");
		mv(r, 2, true, TS_MOVED, "b right: stays at the end of the last stack", "T(T(1,3),T(4,5,2))");
		mv(r, 2, true, TS_AT_END, "b at the very end", "T(T(1,3),T(4,5,2))");
		mv(r, 2, false, TS_MOVED, "b left", "T(T(1,3),T(4,2,5))");
		mv(r, 2, false, TS_MOVED, "b left: stays at the front of its stack", "T(T(1,3),T(2,4,5))");
		mv(r, 2, false, TS_MOVED, "b left again: enters the first stack", "T(T(1,2,3),T(4,5))");
		ts_free(r);
	}
	/* moving between two groups of one parent: lands at the boundary */
	{
		TsNode *r = T(3, Ct(2, L(1), L(2)), L(3), Rt(2, L(4), L(5)));
		mv(r, 3, false, TS_MOVED, "c left: enters the column between its members", "T(C(1,3,2),R(4,5))");
		ts_free(r);
	}
	/* a new window: after the focused tab, one level up when it is last */
	{
		TsNode *r = T(2, T(3, L(1), L(2), L(3)), L(4));
		ts_insert(r, W(2), W(9), true, true);
		check("new window after a middle tab joins its inner stack", r, "T(T(1,2,9,3),4)");
		ts_free(r);
		r = T(2, T(3, L(1), L(2), L(3)), L(4));
		ts_insert(r, W(3), W(9), true, true);
		check("new window after the last inner tab goes one level up", r, "T(T(1,2,3),9,4)");
		ts_free(r);
		r = T(2, L(1), L(2));
		ts_insert(r, W(2), W(9), true, true);
		check("a flat stack: simply after the focused tab", r, "T(1,2,9)");
		ts_insert(r, W(1), W(8), false, false);
		check("insert before", r, "T(8,1,2,9)");
		ts_free(r);
	}
	/* removing a window dissolves a group of one */
	{
		TsNode *r = T(2, Ct(2, L(1), L(2)), L(3));
		int left = ts_remove(r, W(1));
		check("removing a column member dissolves the column", r, "T(2,3)");
		total++;
		if (left != 2) {
			fails++;
			printf("FAIL remove count %d\n", left);
		}
		ts_replace(r, W(3), W(7));
		check("replace", r, "T(2,7)");
		ts_free(r);
	}
	/* shares: kept while untouched, equal after the membership changes */
	{
		TsNode *g = ts_new_group(TS_R);
		ts_add(g, L(1), 0.7f);
		ts_add(g, L(2), 0.3f);
		total++;
		if (!(ts_share(g, 0) > 0.69f && ts_share(g, 0) < 0.71f)) {
			fails++;
			printf("FAIL shares kept: %f\n", ts_share(g, 0));
		} else
			printf("ok   shares kept while untouched (%.2f)\n", ts_share(g, 0));
		TsNode *r = T(1, g);
		g->parent = r;
		r->kid[0] = g;
		ts_insert(r, W(1), W(3), true, false);
		total++;
		if (!(ts_share(g, 0) > 0.33f && ts_share(g, 0) < 0.34f)) {
			fails++;
			printf("FAIL shares reset: %f\n", ts_share(g, 0));
		} else
			printf("ok   shares reset when membership changes (%.2f)\n", ts_share(g, 0));
		ts_free(r);
	}
	/* sizes reset only in the group whose membership changed (same axis) */
	{
		TsNode *c1 = ts_new_group(TS_C), *c2 = ts_new_group(TS_C);
		ts_add(c1, L(1), 0.6f); /* a is taller than b */
		ts_add(c1, L(2), 0.4f);
		ts_add(c2, L(3), 0.5f);
		ts_add(c2, L(4), 0.5f);
		TsNode *r = ts_new_group(TS_T);
		r->orient = TS_ORIENT_R;
		ts_add(r, c1, 0.55f); /* the first column is wider */
		ts_add(r, c2, 0.45f);
		ts_insert(r, W(1), W(9), true, true); /* spawn from a: joins its column */
		total++;
		bool col_reset = ts_share(c1, 0) > 0.33f && ts_share(c1, 0) < 0.34f;
		bool row_kept = ts_share(r, 0) > 0.54f && ts_share(r, 0) < 0.56f;
		bool other_kept = ts_share(c2, 0) > 0.49f && ts_share(c2, 0) < 0.51f;
		if (col_reset && row_kept && other_kept)
			printf("ok   a new window resets its column's heights, not the row's widths\n");
		else {
			fails++;
			printf("FAIL axis-local reset: col=%d row=%d other=%d\n", col_reset, row_kept, other_kept);
		}
		/* from the last window of the column: the row gains a member, widths reset */
		ts_insert(r, W(2), W(8), true, true);
		total++;
		if (ts_share(r, 0) > 0.33f && ts_share(r, 0) < 0.34f &&
			ts_share(c2, 0) > 0.49f && ts_share(c2, 0) < 0.51f)
			printf("ok   from a column's last window the row's widths reset, other columns' heights stay\n");
		else {
			fails++;
			printf("FAIL level-up reset: row=%f\n", ts_share(r, 0));
		}
		ts_free(r);
	}
	printf("\n%d/%d passed\n", total - fails, total);
	return fails ? 1 : 0;
}
