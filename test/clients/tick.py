import sys, time, gi
gi.require_version("Gtk","3.0")
from gi.repository import Gtk, GLib
n=sys.argv[1]; out=sys.argv[2]
log=open(out+"/tick"+n+".log","w",buffering=1)
cnt=[0]
w=Gtk.Window(title="t"+n); w.set_default_size(300,200)
da=Gtk.DrawingArea()
def draw(wd,cr):
    cr.set_source_rgb(0.1,0.1,0.15); cr.paint(); cr.set_source_rgb(1,1,1)
    cr.move_to(20,80); cr.set_font_size(60); cr.show_text("%d"%cnt[0])
    log.write("%.3f draw %d\n"%(time.time(),cnt[0])); return False
da.connect("draw",draw)
def tick():
    cnt[0]+=1; da.queue_draw(); return True
GLib.timeout_add(100,tick)
w.add(da); w.connect("destroy",Gtk.main_quit); w.show_all(); Gtk.main()
