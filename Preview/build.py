from pathlib import Path
from base64 import b64encode
import json
p = Path(__file__).resolve().parent
art={name:'data:image/jpeg;base64,' + b64encode((p.parent/'Art'/f'{name}.jpg').read_bytes()).decode('ascii') for name in ('Cabin','Aurora','Twilight')}
html=(p/'template.html').read_text().replace('__CORE__',(p/'core.js').read_text()).replace('__ART__',json.dumps(art))
(p.parent/'Annan-WinterDesk-Preview.html').write_text(html)
