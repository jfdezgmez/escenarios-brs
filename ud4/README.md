# UD4 · Autenticación

Escenarios dockerizados de autenticación y control de acceso. Cada uno es un contenedor independiente con interfaz web: solo necesitas Docker.

| Escenario | Qué practicas | Carpeta |
| --- | --- | --- |
| 🧑‍💻 **Biometría + Liveness** | Reconocimiento facial por embeddings, prueba de vida (parpadeo), verificación 1:1 e identificación 1:N | [`biometria`](biometria/README.md) |
| 🔐 **TOTP (RFC 6238)** | Algoritmo de doble factor basado en tiempo (HOTP → TOTP), enrolamiento con QR, tolerancia de ventana, bloqueo anti-fuerza-bruta | [`totp-rfc6238`](totp-rfc6238/README.md) |

## Arranque

```bash
# Biometría + Liveness
cd ud4/biometria
docker compose up --build      # -> http://localhost:5000

# TOTP (RFC 6238)
cd ud4/totp-rfc6238
docker compose up --build      # -> http://localhost:5000
```

> ⚠️ Los dos usan el puerto 5000. Para tenerlos arrancados a la vez, cambia el mapeo de uno de ellos en su `docker-compose.yml` (por ejemplo, `"5001:5000"`).

Cada carpeta tiene su README con el fundamento teórico, la explicación fichero a fichero, las variables de entorno y los ejercicios. Léelo antes de empezar.
