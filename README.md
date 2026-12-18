# Мої проєкти

Особистий сайт і код робіт. Без фреймворків: HTML і CSS.

| Папка | Що в ній |
|---|---|
| `site/` | сам сайт |
| `projects/devbar/` | DevBar: моніторинг сайтів, серверів, GitHub Actions і Docker у рядку меню macOS |
| `projects/macload/` | MacLoad: CPU, RAM і SSD на робочому столі macOS |
| `check.py` | перевірка сайту перед публікацією |

## Публікація

Кожна зміна в гілці `main` запускає GitHub Actions: спершу `check.py` шукає биті посилання,
картинки без опису й забуті заглушки, і лише потім сайт публікується на GitHub Pages.
Якщо перевірка не пройшла, стара версія сайту лишається на місці.

## Запуск

```bash
python3 check.py
python3 -m http.server -d site 8000
```

Застосунки збираються на macOS без Xcode, досить Command Line Tools: `./build.sh` у папці проєкту.
