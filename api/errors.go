package api

import (
	"net/http"

	"dv-page/httpx"
)

// failure 是一类错误响应的全部事实：状态码、业务错误码、文案键。三者写在一处，
// 调用点就不用各自拼，也不会出现「404 配 NOT_FOUND」之外的搭配。
type failure struct {
	status int
	code   string
	key    string
}

var (
	failInternal         = failure{http.StatusInternalServerError, "INTERNAL", "error.internal"}
	failMethodNotAllowed = failure{http.StatusMethodNotAllowed, "METHOD_NOT_ALLOWED", "error.method-not-allowed"}
	failNotFound         = failure{http.StatusNotFound, "NOT_FOUND", "error.not-found"}
	failTooManyRequests  = failure{http.StatusServiceUnavailable, "TOO_MANY_REQUESTS", "error.too-many-requests"}
	failUnauthorized     = failure{http.StatusUnauthorized, "UNAUTHORIZED", "error.unauthorized"}
	failUnavailable      = failure{http.StatusServiceUnavailable, "UNAVAILABLE", "error.unavailable"}
)

func (s *server) fail(w http.ResponseWriter, r *http.Request, f failure) {
	httpx.WriteError(w, s.logger(), f.status, negotiateLanguage(r), f.code, f.key)
}
