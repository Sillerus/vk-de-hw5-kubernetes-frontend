# ДЗ 5. Kubernetes: задания, ресурсы и планирование

Инженерия данных, VK Education. Вариант 8: «Программист, разработчик», Frontend.
Выполнил: Московкин Александр Николаевич, ИСУ 472264, группа J3312.

Расчёт пар навыков из ДЗ 3 упакован в образ и запускается в Kubernetes (kind v0.29.0, Kubernetes v1.33.1,
Docker Desktop на Windows) как Job: OOMKilled и подбор предела памяти по измеренному пику, хранилище
RustFS из ДЗ 2 внутри кластера, параллельный расчёт Indexed Job по частям файла, ожидание при нехватке
CPU, вытеснение по приоритету и квота пространства имён. Отчёт: [`report/report.pdf`](report/report.pdf).

## Результаты

| Шаг | Что сделано | Итог (журнал) |
|---|---|---|
| Кластер и образ | kind, 1 узел, 16 CPU; образы `hw5/pairs-job:1.0`, `hw5/rustfs:1.0.1` на `ubuntu:24.04` | `logs/00_cluster.txt`, `logs/01_images.txt` |
| 1. Память | предел 256 МиБ при частях по 256 МиБ | `OOMKilled`, код 137 |
| | замер с пределом 2 ГиБ | пик cgroup `memory.peak` 818,0 МиБ |
| | предел = пик × 1,2, вверх до 16 МиБ | 992 МиБ |
| | проверка пределом 768 МиБ (ниже пика) | `OOMKilled` на второй части |
| | рабочий запуск 992 МиБ, QoS Guaranteed | Completed, пик 817,8 МиБ, топ-10 = ДЗ 3 (`logs/10_step1_memory.txt`) |
| 2. S3 в кластере | RustFS 1.0.1 StatefulSet, 4 PVC, EC:2; перенос объекта из хранилища ДЗ 2 | 10,6 с, SHA-256 совпал |
| | Indexed Job: 8 частей, parallelism 3 | 3 волны, `Completed Indexes: 0-7`, пик пода 242-245 МиБ |
| | сведение частей | 23 204 пары, 121 358 вхождений, топ-10 и SHA-256 `k2_pairs.csv` = ДЗ 3 (`logs/20_step2_s3_parallel.txt`) |
| 3. Планирование | два задания по 11 100m CPU (75 % свободного CPU узла) | второе в `Pending` (`Insufficient cpu`) 31 с |
| | `hw5-low` работает, приходит `hw5-high` | `Preempted`, срочный запущен через 5 с, низкий перезапущен, Job без ошибок |
| | ResourceQuota `requests.memory: 1536Mi`, два задания по 992 МиБ | `exceeded quota`, второй под создан после завершения первого (`logs/30_step3_scheduling.txt`) |

Топ-10 пар (совпадает с ДЗ 3 во всех запусках): javascript + typescript 1654, javascript + react 1406,
react + typescript 1320, git + javascript 1307, html + javascript 1058, css + javascript 909,
css + html 842, git + typescript 790, html5 + javascript 780, css3 + javascript 757.
SHA-256 `k2_pairs.csv`: `f073918f0709a7cb407b6899d3e147bebc09b1aa0e5d61d9a2a25bb05da71ed0`.

## Структура

```text
run_all.ps1                     запуск всего прогона из PowerShell
toolbox/Dockerfile              рабочий образ: bash, Docker CLI, kind, Python 3 + boto3
Dockerfile, Dockerfile.rustfs   образы расчёта и хранилища
app/pairs_job.py                режимы single, map (Indexed Job), reduce; сверка с ДЗ 3; пик памяти
app/s3tool.py                   загрузка и перенос объекта между хранилищами с проверкой SHA-256
app/hw3/                        код расчёта из ДЗ 3
app/ref/hw3_top10_pairs.csv     эталонный топ-10 ДЗ 3
k8s/                            манифесты: 00 пространство имён, 10-12 шаг 1, 20-23 шаг 2, 30-35 шаг 3
scripts/                        кластер kind, сборка образов, хранилище ДЗ 2, шаги 1-3, run_all.sh
logs/                           журналы запусков, по которым написан отчёт
report/                         отчёт (Typst) и снимки экрана, построенные из logs/
```

## Запуск (Windows, Docker Desktop)

Нужны запущенный Docker Desktop и файл `it_vacancies_2024.csv` из ДЗ 2-3 в папке над репозиторием.
В PowerShell из папки репозитория:

```powershell
powershell -ExecutionPolicy Bypass -File .\run_all.ps1
# другая папка с данными: .\run_all.ps1 -DataDir D:\data
```

`run_all.ps1` скачивает kind и RustFS 1.0.1 с GitHub (в репозиторий они не входят), собирает образ
`hw5/toolbox` и запускает в нём `scripts/run_all.sh` с сокетом Docker Desktop. Скрипт создаёт кластер
kind `hw5`, собирает образы и загружает их в узел, поднимает хранилище ДЗ 2 в контейнере `hw5-host-s3`,
выполняет шаги 1-3 и пишет все выводы в `logs/`. Около 10 минут.

Пересборка отчёта: `cd report && python3 -c "import typst; typst.compile('main.typ', output='report.pdf', font_paths=['fonts'], root='..')"`.
