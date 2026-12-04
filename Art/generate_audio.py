"""Original procedural audio; no sampled or third-party music."""
from pathlib import Path
import math, struct, wave
rate=16000; beat=.53
lines=[([67,71,74,76,74,71,69,None],[43,50]),([64,67,71,74,71,67,62,None],[40,47]),([65,69,72,77,76,72,69,None],[41,48]),([67,71,74,79,76,74,67,None],[43,50])]
data=[0.0]*(int(len(lines)*8*beat*rate)+1)
def tone(start,length,n,g):
 f=440*2**((n-69)/12)
 for j in range(int(length*rate)):
  at=int(start*rate)+j
  if at>=len(data):break
  t=j/rate;env=min(1,t*80)*math.exp(-t*3.8)*min(1,(length-t)*10)
  data[at]+=g*env*(math.sin(math.tau*t*f)+.16*math.sin(math.tau*t*f*2.01)+.08*math.sin(math.tau*t*f*3.0))
for k,(mel,chord) in enumerate(lines):
 for i,n in enumerate(mel):
  if n is not None:tone((k*8+i)*beat,1.18,n,.24)
 for idx,n in enumerate(chord):
  for t in (0,4):tone((k*8+t+idx*.21)*beat,1.7,n,.14)
with wave.open(str(Path(__file__).with_name('WinterLullaby.wav')),'wb') as audio:
 audio.setparams((1,2,rate,0,'NONE','not compressed'))
 audio.writeframes(b''.join(struct.pack('<h',round(max(-.95,min(.95,x))*32767)) for x in data))
