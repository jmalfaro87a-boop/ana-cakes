# Ana Cakes · Cómo publicar la versión pública

La app es un solo archivo (`index.html`) más las fotos. Con Supabase como base de datos, los clientes pueden hacer pedidos y ver su estado desde cualquier celular, sin crear cuenta.

## 1. Base de datos (Supabase, gratis)

1. Crea una cuenta en https://supabase.com y un proyecto nuevo (nombre: `ana-cakes`, región: *East US*). Guarda la contraseña de la base de datos.
2. Menú **SQL Editor** → *New query* → pega todo el contenido de `supabase/schema.sql` → **Run**.
3. Menú **Authentication → Users → Add user → Create new user**: crea un usuario (correo y contraseña) para cada administradora. Marca *Auto Confirm User*.
4. Menú **Authentication → Sign In / Providers**: desactiva **Allow new users to sign up** (así nadie más puede crear cuentas).
5. En **SQL Editor**, ejecuta esto con los correos reales para darles permiso de administración:
   ```sql
   insert into admins (user_id)
   select id from auth.users where email in ('correo1@ejemplo.com', 'correo2@ejemplo.com');
   ```
6. Menú **Project Settings → API** (o *Data API*): copia **Project URL** y la clave **anon public**.
   Esa clave es pública por diseño (va dentro de la página); la seguridad la ponen las reglas del archivo SQL.
   **Nunca** compartas la clave `service_role`.

## 2. Conectar la app

En `index.html`, busca esta línea y pega los dos valores:

```js
const SB={url:'',key:''};
// ejemplo: const SB={url:'https://abcd1234.supabase.co',key:'eyJhbGciOi...'};
```

## 3. Publicar la página (gratis)

Sube la carpeta (`index.html` y los `.jpg`) a un repositorio de GitHub y conéctalo a **Vercel** o **Netlify** (*Add new project → Import* desde GitHub, sin configuración extra). Te dan un link como `ana-cakes.vercel.app`, que puedes compartir por WhatsApp e Instagram.

## Qué cambia frente al prototipo

| | Prototipo (claude.ai) | Versión pública |
|---|---|---|
| Clientes | Necesitan cuenta de claude.ai | Cualquier persona con el link |
| Administración | PIN visual (1225) | Correo y contraseña reales |
| "Mis pedidos" | Revisa los datos en el navegador | El servidor solo entrega los pedidos de ese teléfono si el código coincide |
| Precios y total | Los calcula la página | Los calcula el servidor (tabla `products`) |

Si cambian los precios: actualiza la tabla `products` en Supabase **y** la lista `PRODS` en `index.html`.

## Próxima fase: WhatsApp automático

Requiere WhatsApp Business Cloud API (Meta), un número dedicado, plantillas aprobadas y una función de Supabase que envíe el mensaje al registrar el pedido o cambiar su estado. Meta cobra un monto pequeño por cada mensaje de notificación.
