"""Render the platform's bundled license texts verbatim in an offline reader."""
from html import escape
from pathlib import Path
import sys

documents = [
    ('Alocal', 'Alocal', 'アプリ本体', 'MIT License'),
    ('LFM', 'LFM3-1.7B', 'ダウンロードするモデル', 'LFM Open License v1.0'),
    ("Loyal", "Pack of Pups", "Loyal AI・追加モデル", "Apache License 2.0"),
    ('Pi', 'Pi', 'エージェント基盤', 'MIT License'),
    ('Node', 'Node.js', '実行環境', 'ライセンスと著作権表示'),
    ('ThirdParty', 'その他のソフトウェア', 'llama.cpp・依存ライブラリ', 'ライセンスと著作権表示'),
]

def render(directory):
    links, sections = [], []
    for key, name, role, license_name in documents:
        text = (directory / 'Licenses' / (key + '.txt')).read_text(encoding='utf-8')
        if not text.strip():
            raise ValueError('Empty license: ' + key)
        links.append(f'<a href="#{key}">{name}<small>{role}</small></a>')
        sections.append(f'<article tabindex="-1" id="{key}"><h2>{name}</h2>'
                        f'<p>{license_name}</p><pre lang="en">{escape(text)}</pre></article>')
    template = Path(__file__).with_name('licenses.html').read_text(encoding='utf-8')
    page = template.replace('<!--links-->', ''.join(links)).replace('<!--texts-->', ''.join(sections))
    (directory / 'licenses.html').write_text(page, encoding='utf-8')

if __name__ == '__main__':
    render(Path(sys.argv[1]))
