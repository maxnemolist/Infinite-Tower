extends RefCounted
## EventBus — лёгкая шина событий application-уровня (этап 1; docs/ARCHITECTURE.md §3.5).
## Без глобальной регистрации и сцен: экземпляр создаётся владельцем (сессия/контроллер) и
## передаётся сервисам. Доставка синхронная, в порядке подписки; payload — словарь
## данных без ссылок на сцену. События — уведомления: бизнес-правила не зависят
## от подписчиков.

var _subscriptions: Dictionary = {}

## Подписка на событие. Повторная подписка того же Callable игнорируется.
## Возвращает true, если подписка добавлена.
func subscribe(event_name: String, handler: Callable) -> bool:
	var key := event_name.strip_edges()
	if key.is_empty() or not handler.is_valid():
		return false
	var handlers: Array = _subscriptions.get(key, [])
	for existing in handlers:
		if existing == handler:
			return false
	handlers.append(handler)
	_subscriptions[key] = handlers
	return true

## Отписка; возвращает true, если подписка была найдена и удалена.
func unsubscribe(event_name: String, handler: Callable) -> bool:
	var key := event_name.strip_edges()
	if not _subscriptions.has(key):
		return false
	var handlers: Array = _subscriptions[key]
	for index in range(handlers.size()):
		if handlers[index] == handler:
			handlers.remove_at(index)
			if handlers.is_empty():
				_subscriptions.erase(key)
			return true
	return false

## Синхронная публикация: вызывает подписчиков в порядке подписки (снимок списка,
## поэтому отписка/подписка во время доставки безопасна). Возвращает число доставок.
func publish(event_name: String, payload: Dictionary = {}) -> int:
	var key := event_name.strip_edges()
	if not _subscriptions.has(key):
		return 0
	var snapshot: Array = (_subscriptions[key] as Array).duplicate()
	var delivered := 0
	for raw_handler in snapshot:
		if typeof(raw_handler) != TYPE_CALLABLE:
			continue
		var handler: Callable = raw_handler
		if not handler.is_valid():
			continue
		# Каждому подписчику — своя глубокая копия payload: мутация в одном
		# обработчике не влияет на следующих и на публикующий код.
		handler.call(payload.duplicate(true))
		delivered += 1
	return delivered

func has_subscribers(event_name: String) -> bool:
	return subscriber_count(event_name) > 0

func subscriber_count(event_name: String) -> int:
	var key := event_name.strip_edges()
	if not _subscriptions.has(key):
		return 0
	return (_subscriptions[key] as Array).size()

## Отсортированный список имён событий с активными подписками (детерминированно).
func event_names() -> PackedStringArray:
	var names: Array[String] = []
	for key in _subscriptions.keys():
		names.append(String(key))
	names.sort()
	return PackedStringArray(names)

func clear() -> void:
	_subscriptions.clear()
