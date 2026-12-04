"""Original deterministic vector scene, no imported graphics."""
import math, random, pathlib
R=random.Random(41118)
p=pathlib.Path(__file__).resolve().parent
for name,sky,low,moon,warm in [('Cabin','#070f29','#31588a','#d3eafa','#ffbd65'),('Aurora','#081b32','#225467','#d1fae5','#ffa666'),('Twilight','#231338','#785674','#f9e3da','#ffd17f')]:
 R.seed(41118)
 a=['<svg xmlns="http://www.w3.org/2000/svg" width="2400" height="1500" viewBox="0 0 1200 750">',f'<defs><linearGradient id="s" x2="0" y2="1"><stop stop-color="{sky}"/><stop offset="1" stop-color="{low}"/></linearGradient><linearGradient id="g" x2="0" y2="1"><stop stop-color="#adc5db"/><stop offset=".52" stop-color="#547697"/><stop offset="1" stop-color="#172b4b"/></linearGradient><radialGradient id="m"><stop stop-color="{moon}" stop-opacity=".3"/><stop offset="1" stop-color="{moon}" stop-opacity="0"/></radialGradient><radialGradient id="w"><stop stop-color="{warm}" stop-opacity=".52"/><stop offset="1" stop-color="{warm}" stop-opacity="0"/></radialGradient></defs><path fill="url(#s)" d="M0 0h1200v750H0z"/>']
 for i in range(290):
  x,y=R.randrange(1200),R.randrange(500)
  a.append(f'<circle cx="{x}" cy="{y}" r="{R.uniform(.25,1.4):.2f}" fill="#d9efff" opacity="{R.uniform(.2,.85):.2f}"/>')
 a += [f'<circle cx="907" cy="166" r="141" fill="url(#m)"/><circle cx="907" cy="166" r="36" fill="{moon}"/>']
 if name=='Aurora':
  a+=['<path d="M-20 256Q224 70 489 189T1196 60Q873 297 550 234T-20 285Z" fill="#48dbb3" opacity=".16"/><path d="M87 206Q287 135 499 190T1183 85" fill="none" stroke="#84ffd6" stroke-width="2" opacity=".55"/>']
 for d,c in [('M0 521 204 257 295 375 419 224 616 478 785 285 901 383 1030 237 1200 438V750H0Z','#416184'),('M0 529 236 350 344 462 514 307 696 515 948 351 1200 501V750H0Z','#304e70'),('M0 493 108 450 278 559 485 408 682 522 825 420 1200 555V750H0Z','#243e60')]:
  a+=[f'<path d="{d}" fill="{c}"/>']
 a+=['<path d="m116 371 88-114 91 118-48-29-34 18-22-29-33 18m192-49 69-80 92 118-48-36-30 19-18-35-43 20m580-23 78-50 83 98-52-28-21 17-23-29z" fill="#9db6d2" opacity=".8"/>','<path d="M0 575Q218 508 446 591T1200 561V750H0Z" fill="url(#g)"/>']
 def tree(x,y,h,c):
  s=[f'<path d="M{x-3} {y}h6v{-h*.72:.1f}h-6z" fill="#1a253d"/>']
  for i in range(4):
   top=y-h+i*h*.22; w=h*(.12+i*.043)
   s+=[f'<path d="M{x} {top:.1f} {x-w:.1f} {top+h*.38:.1f} {x+w:.1f} {top+h*.38:.1f}Z" fill="{c}"/>',f'<path d="M{x} {top:.1f} {x-w:.1f} {top+h*.38:.1f} {x-4:.1f} {top+h*.25:.1f} {x+w*.6:.1f} {top+h*.33:.1f}Z" fill="#adc8e2" opacity=".67"/>']
  return ''.join(s)
 for i in range(38):
  x=i*33+R.randrange(15);y=R.randint(552,598);a.append(tree(x,y,R.randint(23,71),'#203951'))
 a+=['<path d="M0 651Q240 579 460 647T1200 636V750H0Z" fill="#7293b6"/>','<path d="M390 750Q478 680 658 669T788 622Q825 638 735 678T566 750Z" fill="#bed5e8" opacity=".54"/>','<ellipse cx="798" cy="640" rx="185" ry="105" fill="url(#w)"/>','<path d="M690 564h221v82H690z" fill="#382936"/><path d="M689 570 790 463 915 574H689z" fill="#443046"/><path d="M872 494h22v63h-22z" fill="#4a3b51"/><path d="M867 493h31v8h-31z" fill="#c5dbef"/><path d="m680 569 109-113 128 111-13 14L789 482l-99 101z" fill="#d9eafb"/><path d="M705 593h191m-191 14h191m-191 14h191m-191 15h191" stroke="#72515a" stroke-width="2"/><path d="M776 579h40v67h-40z" fill="#211b29"/>']
 for x,y,w,h in [(721,579,40,35),(841,579,42,35),(774,511,32,30),(785,589,22,31)]:
  a += [f'<ellipse cx="{x+w/2}" cy="{y+h/2}" rx="61" ry="50" fill="url(#w)"/><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="2" fill="{warm}" stroke="#2e2636" stroke-width="4"/><path d="M{x+w/2} {y}v{h}m{-w/2} {-h/2}h{w}" stroke="#58383a" stroke-width="2"/>']
 for i in range(22):
  x=694+i*9.7;y=565+math.sin(i*.43)*3
  a.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="2.4" fill="{["#ffd688","#ed97a0","#8cd8c9"][i%3]}"/>')
 for x,y,h in [(20,754,280),(97,729,165),(196,690,172),(1100,742,226),(1180,756,295),(1030,690,120)]:
  a.append(tree(x,y,h,'#13273f'))
 a+=['<path d="M0 710Q185 660 270 722T720 731 1200 702V750H0Z" fill="#b7cee7" opacity=".52"/>','</svg>']
 (p/(name+'.svg')).write_text(''.join(a))
