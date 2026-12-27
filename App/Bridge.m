#import <Python/Python.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import "Bridge.h"

#include <netinet/in.h>
#include <sys/socket.h>

static BOOL (^isCancelled)(void);
static uint32_t wifiIndex;

static PyObject *bindWifi(PyObject *self, PyObject *args) {
    int fd, family;
    if (!PyArg_ParseTuple(args, "ii", &fd, &family)) return NULL;
    if (!wifiIndex || !isCancelled || isCancelled() || (family != AF_INET && family != AF_INET6)) {
        PyErr_SetString(PyExc_OSError, "Waiting for Wi-Fi.");
        return NULL;
    }
    int level = family == AF_INET ? IPPROTO_IP : IPPROTO_IPV6;
    int option = family == AF_INET ? IP_BOUND_IF : IPV6_BOUND_IF;
    if (setsockopt(fd, level, option, &wifiIndex, sizeof(wifiIndex)) < 0)
        return PyErr_SetFromErrno(PyExc_OSError);
    Py_RETURN_NONE;
}

static PyObject *evaluate(PyObject *self, PyObject *args) {
    const char *code;
    if (!PyArg_ParseTuple(args, "s", &code)) return NULL;
    @autoreleasepool {
        // Fresh JS VM for each challenge, no browser cookies or native APIs.
        JSContext *context = [JSContext new];
        [context evaluateScript:@"var console = {log: function(s) { globalThis.__result = s; }};"];
        [context evaluateScript:[NSString stringWithUTF8String:code]];
        if (context.exception || [context[@"__result"] isUndefined]) {
            PyErr_SetString(PyExc_RuntimeError, "JavaScriptCore could not process this player.");
            return NULL;
        }
        return PyUnicode_FromString([context[@"__result"] toString].UTF8String);
    }
}

static PyMethodDef methods[] = {
    {"bind_wifi", bindWifi, METH_VARARGS, NULL},
    {"evaluate", evaluate, METH_VARARGS, NULL},
    {NULL, NULL, 0, NULL}
};
static struct PyModuleDef nativeModule = {PyModuleDef_HEAD_INIT, "playdrop_native", NULL, -1, methods};
static PyObject *initNative(void) {
    PyObject *module = PyModule_Create(&nativeModule);
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                        inDomains:NSUserDomainMask].firstObject;
    NSString *root = [support.path stringByAppendingPathComponent:@"Engines"];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    if (!module || PyModule_AddStringConstant(module, "engine_root", root.UTF8String) ||
        PyModule_AddStringConstant(module, "revision", [info[@"AppRevision"] UTF8String]) ||
        PyModule_AddStringConstant(module, "bundled", [info[@"EngineVersion"] UTF8String])) {
        Py_XDECREF(module);
        return NULL;
    }
    return module;
}

static NSString *failure(NSString *reason) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"error": reason} options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSString *initializeEngine(void) {
    PyPreConfig pre;
    PyPreConfig_InitIsolatedConfig(&pre);
    pre.utf8_mode = 1;
    PyStatus status = Py_PreInitialize(&pre);
    if (PyStatus_Exception(status) || PyImport_AppendInittab("playdrop_native", initNative) != 0)
        return @"Unable to prepare Python.";
    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.write_bytecode = 0;
    config.install_signal_handlers = 0;
    NSString *home = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"python"];
    status = PyConfig_SetBytesString(&config, &config.home, home.fileSystemRepresentation);
    // AppleFrameworkLoader resolves .fwork paths relative to sys.executable.
    if (!PyStatus_Exception(status))
        status = PyConfig_SetBytesString(&config, &config.executable, NSBundle.mainBundle.executablePath.fileSystemRepresentation);
    if (!PyStatus_Exception(status)) status = Py_InitializeFromConfig(&config);
    NSString *error = PyStatus_Exception(status) ? @"Unable to start the embedded Python runtime." : nil;
    PyConfig_Clear(&config);
    if (!error) PyEval_SaveThread();
    return error;
}

NSString *PDResolve(NSString *request, uint32_t interfaceIndex, BOOL (^cancelled)(void)) {
    static dispatch_once_t once;
    static NSString *error;
    dispatch_once(&once, ^{ error = initializeEngine(); });
    if (error) return failure(error);
    PyGILState_STATE state = PyGILState_Ensure();
    wifiIndex = interfaceIndex;
    isCancelled = [cancelled copy];
    PyObject *module = PyImport_ImportModule("engine_loader");
    PyObject *result = module ? PyObject_CallMethod(module, "run", "s", request.UTF8String) : NULL;
    const char *raw = result ? PyUnicode_AsUTF8(result) : NULL;
    NSString *response;
    if (raw) {
        response = [NSString stringWithUTF8String:raw];
    } else {
        PyObject *exception = PyErr_GetRaisedException();
        PyObject *message = exception ? PyObject_Str(exception) : NULL;
        const char *details = message ? PyUnicode_AsUTF8(message) : NULL;
        response = failure(details ? [NSString stringWithUTF8String:details] : @"Engine unavailable.");
        Py_XDECREF(message);
        Py_XDECREF(exception);
        PyErr_Clear();
    }
    Py_XDECREF(result);
    Py_XDECREF(module);
    isCancelled = nil;
    wifiIndex = 0;
    PyGILState_Release(state);
    return response;
}
