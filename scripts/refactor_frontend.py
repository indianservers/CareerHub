"""Split the initial UI implementation into feature libraries."""
from pathlib import Path
root = Path('frontend/lib')
source = (root / 'main.dart').read_text(encoding='utf-8')
if "part '" in source:
    raise SystemExit('Already split')
markers = ['class Brand ', 'class LoginPage ', 'class AppShell ', 'class Remote ', 'class Dashboard ',
           'class DirectoryPage ', 'class FieldSpec ', 'class DetailPage ', 'class SettingsPage ', 'class ReportsPage ', 'class UpcomingPage ']
positions = [source.index(marker) for marker in markers] + [len(source)]
blocks = [source[positions[i]:positions[i+1]] for i in range(len(markers))]
files = {'core/widgets/widgets.dart': blocks[0] + blocks[3], 'features/auth/login_page.dart': blocks[1],
         'app/shell.dart': blocks[2], 'features/dashboard/dashboard.dart': blocks[4],
         'features/students/directory_page.dart': blocks[5], 'shared/editor.dart': blocks[6],
         'features/students/detail_page.dart': blocks[7], 'features/settings/settings_page.dart': blocks[8],
         'features/reports/reports_page.dart': blocks[9], 'features/placement/upcoming_page.dart': blocks[10]}
for name, body in files.items():
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    relative = '../' * (len(Path(name).parts)-1) + 'main.dart'
    path.write_text("part of '" + relative + "';\n\n" + body.replace('saveDownload(List', 'await saveDownload(List'), encoding='utf-8')
prefix = source[:positions[0]]
insert = prefix.index('\nconst navy')
prefix = prefix[:insert] + '\n' + '\n'.join("part '" + name + "';" for name in files) + '\n' + prefix[insert:]
(root / 'main.dart').write_text(prefix, encoding='utf-8')
