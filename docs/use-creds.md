# 🔑 Команда: `aia use-creds <project>`

Загружает переменные окружения из `.env` файла проекта в `secrets-proxy` для безопасного использования агентом.

[⬅️ Назад к оглавлению](cmd.md)

---

### Сценарии использования

| №   | Условия / Сценарий          | Ожидаемое поведение                                                                 | Фактический вывод (Скриншот)                                                                                           |
| --- | --------------------------- | ----------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| 1   | **Не указано имя проекта**  | Сообщение: _"Ошибка: Укажите имя проекта. Использование: aia use-creds <project>"_. | <a href="img/14-creds-empty.png"><img src="img/14-creds-empty.png" width="400" alt="aia use-creds empty"></a>          |
| 2   | **Проект запущен**          | Креды успешно загружены в `secrets-proxy`, выводится сообщение об успехе.           | <a href="img/creds-running.png"><img src="img/creds-running.png" width="400" alt="aia use-creds running"></a>          |
| 3   | **Проект остановлен**       | Предупреждение: проект не запущен, предложение запустить его через `aia attach`.    | <a href="img/creds-stopped.png"><img src="img/creds-stopped.png" width="400" alt="aia use-creds stopped"></a>          |
| 4   | **Отсутствует файл `.env`** | Ошибка: _"Файл .env не найден"_ в указанной директории проекта.                     | <a href="img/creds-no-env.png"><img src="img/creds-no-env.png" width="400" alt="aia use-creds no env"></a>             |
| 5   | **Несуществующий проект**   | Ошибка: _"Проект не найден"_.                                                       | <a href="img/creds-no-project.png"><img src="img/creds-no-project.png" width="400" alt="aia use-creds no project"></a> |
| 6   | **С флагом `--force`**      | Креды загружены без интерактивных подтверждений и дополнительных вопросов.          | <a href="img/creds-force.png"><img src="img/creds-force.png" width="400" alt="aia use-creds force"></a>                |
| 7   | **Запущено 2+ проекта**     | Креды загружены только для указанного проекта, другие стеки не затронуты.           | <a href="img/creds-multi.png"><img src="img/creds-multi.png" width="400" alt="aia use-creds multi"></a>                |

---

[⬅️ Назад к оглавлению](cmd.md)
