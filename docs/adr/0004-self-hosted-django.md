# Run a self-hosted Django application with PostgreSQL

Use a Django modular monolith with Django REST Framework, a versioned REST API, an OpenAPI contract for Flutter and Django Admin for internal administration. Ship with Docker Compose and support PostgreSQL as the sole production database, favoring relational constraints and reserving JSONB for dynamic values such as custom fields. This adds a database service to small installations but keeps one persistence model for all deployments.
