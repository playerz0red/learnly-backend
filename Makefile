.PHONY: up down logs reset db run xcode test smoke

up:
	docker compose up --build -d
	@echo "Swagger: http://localhost:8080/docs   Mailpit: http://localhost:8025"

down:
	docker compose down

logs:
	docker compose logs -f app

reset:
	docker compose down -v
	docker compose up --build -d

db:
	docker compose up -d db mailpit

run:
	swift run App serve

xcode:
	open Package.swift

test:
	swift test

smoke:
	./scripts/smoke-test.sh $(or $(BASE),http://localhost:8080)
