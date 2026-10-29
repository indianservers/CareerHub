from pathlib import Path
from uuid import uuid5, NAMESPACE_DNS

def ident(name):
    return str(uuid5(NAMESPACE_DNS, 'placement.tests.' + name))

path = Path('backend/tests/conftest.py')
text = path.read_text()
text = text.replace('import os\n', 'import os\nfrom uuid import uuid5, NAMESPACE_DNS\n\ndef ident(name):\n    return str(uuid5(NAMESPACE_DNS, "placement.tests." + name))\n\n')
for name in ['campus-a', 'campus-b', 'own', 'peer', 'foreign']:
    text = text.replace("id='"+name+"'", "id=ident('"+name+"')")
text = text.replace('Role(id=name, name=name)', "Role(id=ident('role.'+name), name=name)")
text = text.replace('User(id=name,', 'User(id=ident(name),')
text = text.replace("user_id='student'", "user_id=ident('student')")
path.write_text(text)
for path in Path('backend/tests').glob('test_*.py'):
    text = path.read_text()
    for name in ['own', 'peer', 'foreign']:
        text = text.replace('/students/' + name, '/students/' + ident(name))
        text = text.replace("'"+name+"'", "'"+ident(name)+"'")
    for name in ['officer', 'assistant']:
        text = text.replace('/users/' + name, '/users/' + ident(name))
    path.write_text(text)
