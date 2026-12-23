from pathlib import Path
out=Path('assets/rts/workers');out.mkdir(parents=True,exist_ok=True)
DEFS='''<defs><linearGradient id="linen" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#f0e3bd"/><stop offset=".55" stop-color="#cbbb92"/><stop offset="1" stop-color="#958364"/></linearGradient><linearGradient id="skin" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#e2b786"/><stop offset="1" stop-color="#a7744e"/></linearGradient><linearGradient id="steel"><stop stop-color="#dbe0d7"/><stop offset=".5" stop-color="#9eaca7"/><stop offset="1" stop-color="#52635e"/></linearGradient></defs>'''
BODY='''<path d="M28 24q5 1 7 9l-4 2-4-7z" fill="#ac9b75" stroke="#72624b" stroke-width=".7"/><path d="M32 32l3-1 2 6-3 2-2-2z" fill="url(#skin)" stroke="#8b6346" stroke-width=".7"/><path d="M20 22l8 .5 3 5-.7 10 2 5q-8 3-17 0l2-6-1-10z" fill="url(#linen)" stroke="#77674e" stroke-width=".8"/><path d="m21 24-1 12-2 5m8-14 1 10 2 5" fill="none" stroke="#9f8e69" stroke-width=".8"/><path d="m20 24 3 3 4-3-2-2z" fill="#887351"/><path d="m21 23.3 2.2 2.5 2.8-2.2" fill="none" stroke="#f2e5c2" stroke-width="1.1"/><path d="m26 23 3 1 1.7 5-3.2 1-1.4-4z" fill="#577e94" stroke="#364e60" stroke-width=".7"/><path d="m27 24 1.6.8.8 2.6" fill="none" stroke="#9cbdc8" stroke-width=".8"/><path d="M17 24q-4 1-4.5 9l4.5 2 2-7z" fill="url(#linen)" stroke="#847557" stroke-width=".7"/><path d="m12.5 32 5 1-.5 2-5-1z" fill="#e3d3ac"/><path d="m13 34 3 1-.7 5-2 3-2-1.2.5-4z" fill="url(#skin)" stroke="#906547" stroke-width=".6"/><path d="M16.5 37.7q7 2 14.2-.1l.3 3q-7 2-15-.1z" fill="#634832" stroke="#453725" stroke-width=".7"/><rect x="22.5" y="38.6" width="3.7" height="2.9" rx=".35" fill="#c7a761"/><rect x="23.3" y="39.2" width="2.1" height="1.6" fill="#66523a"/><path d="m17 40 4 .5-.1 5-2.8 1-2.3-1 .1-4z" fill="#886542" stroke="#5f482f" stroke-width=".7"/><path d="m17 41 3 1-2 1.3z" fill="#b18a58"/><path d="m21 18 5 .5v5l-2.8 1.1-2.7-2z" fill="#ad7c53"/><path d="m18.7 12.6 2-3.6 6.4.4 3.1 3.4-.4 5-2.7 3.4-4 .3-3.5-2.8z" fill="url(#skin)" stroke="#855c3f" stroke-width=".7"/><path d="m28.8 14.3 1.7.4.2 2.8-1.8 1.1" fill="#c89668" stroke="#926747" stroke-width=".5"/><path d="m18.3 14.5-.3-3.2 2.6-3.3 4.3-.8 4.4 1.8 1.4 3.8-2.3 1-1.7-2.3-3.5.2-2 2.3-.3 3-1.8-.7z" fill="#554331" stroke="#3e3428" stroke-width=".7"/><path d="m20.2 10.6 3-1.6 3.4.8" fill="none" stroke="#8a7450" stroke-width="1"/><path d="m23.8 15.5 1.6.2" stroke="#514434" stroke-width=".8"/><path d="m25.7 16.1.5 1.8-1.1.4" fill="none" stroke="#a4744f" stroke-width=".6"/><path d="m23.9 19.1 2 .2" stroke="#916347" stroke-width=".7"/>'''
LEG_A='''<path d="m24 39 8 1-1 10-3 7-5-1 2-9z" fill="#424735" stroke="#30342a" stroke-width=".8"/><path d="m24 53 5 1-1 5-5 1-3-1 1-3z" fill="#493b2d"/><path d="m22 57 6 .4-.5 2.1-5 .6-2.5-1z" fill="#302921"/>'''
LEG_B='''<path d="m17 39 10 1-3 10-1 8-6-.5-.4-10z" fill="#616449" stroke="#3b3d2f" stroke-width=".8"/><path d="m19 43 2 2-1 10" fill="none" stroke="#838466" stroke-width=".9"/><path d="m17 51 6 1m-6 2 5.7 1" fill="none" stroke="#b6a47c" stroke-width="1.1"/><path d="m17 56 6 1 .6 3-3 1-7-.3-.8-1.8z" fill="#614930"/><path d="m14 59.1 8.8.6v1.2l-9.6-.4z" fill="#352d23"/><path d="m16 57.5 4 .3" stroke="#a48558" stroke-width=".9"/>'''
def tool(kind):
 shaft='<path d="m33.5 44 4-25" stroke="#493b2a" stroke-width="3.1" stroke-linecap="round"/><path d="m33.2 43.5 4-24.5" stroke="#ab8550" stroke-width="1.5" stroke-linecap="round"/>'
 heads={
 'wood':'<path d="m36 19 4-.5 4-2 .6 4-1.1 4-4-2.6-3 .2z" fill="url(#steel)" stroke="#46534c" stroke-width=".8"/><path d="m44 16.5.6 4-1.1 4" fill="none" stroke="#eef0df" stroke-width="1"/>',
 'industry':'<path d="M29 20q7-8 16-2l1 4q-8-5-16 1z" fill="url(#steel)" stroke="#44564f" stroke-width=".8"/>',
 'food':'<path d="m36 19 9 1-1 7-5-.5 1-4-4-.5z" fill="url(#steel)" stroke="#4b5c54" stroke-width=".8"/>',
 'build':'<path d="m31 17 12 1.5 1 6-12-1.5z" fill="#a5804c" stroke="#5a442d" stroke-width="1"/><path d="m31 17 2-2 12 1-2 2.5z" fill="#d1b67b"/><path d="m43 18.5 2-2.5 1 6-2 2.5z" fill="#745634"/>'}
 return shaft+heads[kind]
def svg(pose,kind='wood',frame=0,cargo=''):
 walk=pose in ['walk','carry'];leg_delta=(-1.7 if frame==0 else 1.7) if walk else 0
 legs=f'<g transform="translate({leg_delta} 0)">{LEG_A}</g><g transform="translate({-leg_delta} 0)">{LEG_B}</g>'
 angle=(7 if frame else -3) if pose=='work' else 0
 body=f'<g transform="rotate({angle} 24 42)">{BODY}</g>'
 tools=''
 if pose=='carry':
  if cargo=='wood':
   tools='<g stroke="#674c2e" stroke-width=".8"><path d="m19 31 21 5-2 8-21-5z" fill="#987042"/><path d="m20 28 21 5-2 7-21-5z" fill="#b18a54"/><ellipse cx="19" cy="33" rx="3" ry="4" fill="#dfc28b"/><ellipse cx="18" cy="38" rx="3" ry="4" fill="#d0ab71"/><path d="m28 31-2 10" stroke="#513e2d" stroke-width="2"/></g>'
  else:
   tools='<path d="m25 29 7 1 5 8-2 10-16-2-2-10z" fill="#b99b66" stroke="#705c3e" stroke-width="1"/><path d="m23 34 2 9m8-8-2 9" stroke="#947847" fill="none"/><path d="m25 29 6 1" stroke="#594831" stroke-width="2"/>'
  tools+='<path d="m14 35 8 3 1 3-9-2m18-4-3 5 3 2 4-5" fill="url(#skin)" stroke="#9c714d" stroke-width=".8"/>'
 else:
  rotation=(-36 if frame==0 else 38) if pose=='work' else (4 if pose=='walk' and frame else 0)
  tools=f'<g transform="rotate({rotation} 34 36)">{tool(kind)}</g><path d="m33.5 34 2.3.4.3 2.6-1.4 1.2-2-.9z" fill="#d0a173" stroke="#926646" stroke-width=".7"/>'
 return '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="-8 0 64 64">'+DEFS+'<ellipse cx="24" cy="59" rx="14" ry="3.6" fill="#182319" opacity=".23"/>'+legs+body+tools+'</svg>\n'
(out/'idle.svg').write_text(svg('idle'),encoding='utf-8')
Path('assets/rts/worker.svg').write_text(svg('idle'),encoding='utf-8')
for f in range(2):
 (out/f'walk_{f}.svg').write_text(svg('walk',frame=f),encoding='utf-8')
 for job in ['wood','industry','food','build']:(out/f'{job}_{f}.svg').write_text(svg('work',job,f),encoding='utf-8')
 for cargo in ['wood','sack']:(out/f'carry_{cargo}_{f}.svg').write_text(svg('carry',frame=f,cargo=cargo),encoding='utf-8')
print('Created 15 medieval villager poses and replacement base worker SVG.')