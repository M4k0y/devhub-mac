# Dev Hub para macOS

Contenedor nativo de Dev Hub con WKWebView. Requiere macOS y herramientas de línea de comandos de Xcode.

```sh
swiftc -framework Cocoa -framework WebKit main.swift -o DevHub
```

El ejecutable sirve para pruebas. El funcionamiento como app registrada para enlaces `devhub://` requiere un paquete de macOS con el esquema declarado. En la app existente, **Ver → Abrir copia local** carga `~/Desktop/DevHub.html`.
