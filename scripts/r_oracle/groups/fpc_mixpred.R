# fpc: mixpredictive and mergenormals(method = "predictive") on mclust fits, under set.seed.
#   "mp": (seed, n, p, Gcomp, Gmix, M, what, idx, x n by p row-major): what 0 mean.pred, 1 predcorr[idx + 1]
#   "pr": (seed, n, p, G, cutoff, M, what, idx, x): mergenormals(x, Mclust(x, G = G), method = "predictive", cutoff, M): what 0 predvalues[idx + 1], 1 length(clusternumbers),
#         2 sum(mergedtonumbers * position), 3 sum(clustering * position)
#
# The predictive model universe is shared with the fixture and excludes VVV: the reference mclust's
# EM reports its singular-covariance sentinel (NA) for VVV on some cross-validation splits, where the
# port's EM finds a valid fit, so the selection cannot be compared there; VVV itself is covered by the
# mclust oracles. The order follows scripts/r_oracle/groups/mclust.R's `mods`.
suppressMessages(library(fpc)); suppressMessages(library(mclust))
cases <- list()
set.seed(20269991)
flat <- function(m) as.vector(t(unclass(as.matrix(m))))
add <- function(nm, args, want, rel = 1e-9, abs = 1e-11) if (is.finite(want)) cases[[length(cases) + 1]] <<- case(nm, args, want, rel = rel, abs = abs)
mk <- function(n, p, k, sep) {
  cl <- sample(k, n, TRUE); mu <- matrix(rnorm(k * p) * sep, k, p)
  round(matrix(rnorm(n * p), n, p) + mu[cl, , drop = FALSE], 4)
}
mods <- c("EII", "VII", "EEI", "VEI", "EVI", "VVI", "EEE", "EVE", "VEE", "VVE", "EEV", "VEV", "EVV")
modnames_for <- function(x) if (ncol(as.matrix(x)) == 1) c("E", "V") else mods
# fpc:::mixpredictive with the model universe passed to every mclustBIC call
mixpredictive_m <- function(xdata, Gcomp, Gmix, M = 50) {
  xdata <- as.matrix(xdata); n <- nrow(xdata)
  mn <- modnames_for(xdata)
  nf <- c(floor(n / 2), n - floor(n / 2))
  indvec <- clusterings <- sclusterings <- jclusterings <- classifications <- list()
  prederr <- numeric(0)
  for (l in 1:M) {
    nperm <- sample(n, n)
    indvec[[l]] <- list(); indvec[[l]][[1]] <- nperm[1:nf[1]]; indvec[[l]][[2]] <- nperm[(nf[1] + 1):n]
    for (i in 1:2) {
      clusterings[[i]] <- mclustBIC(xdata[indvec[[l]][[i]], , drop = FALSE], G = Gcomp, modelNames = mn)
      sclusterings[[i]] <- summary(clusterings[[i]], xdata[indvec[[l]][[i]], , drop = FALSE])
      jclusterings[[i]] <- mergenormals(xdata[indvec[[l]][[i]], , drop = FALSE], sclusterings[[i]], method = "demp", numberstop = Gmix)
      j <- 3 - i
      densvalues <- list(); densvalues[[j]] <- matrix(0, nrow = nf[j], ncol = Gmix)
      for (k in 1:Gmix) densvalues[[j]][, k] <- jclusterings[[i]]$probs[jclusterings[[i]]$clusternumbers[k]] * mixdens(jclusterings[[i]]$parameters[[k]]$variance$modelName, xdata[indvec[[l]][[j]], , drop = FALSE], parameters = jclusterings[[i]]$parameters[[k]])
      classifications[[j]] <- apply(densvalues[[j]], 1, which.max)
    }
    ps <- matrix(0, nrow = 2, ncol = Gmix)
    for (i in 1:2) {
      ctable <- xtable(jclusterings[[i]]$clustering, classifications[[i]], Gmix)
      for (k in 1:Gmix) {
        ps[i, k] <- sum(ctable[k, ]^2 - ctable[k, ])
        nik <- sum(jclusterings[[i]]$clustering == k)
        if (nik > 1) ps[i, k] <- ps[i, k] / (nik * (nik - 1)) else ps[i, k] <- 1
      }
    }
    prederr[l] <- mean(c(min(ps[1, ]), min(ps[2, ])))
  }
  list(predcorr = prederr, mean.pred = mean(prederr))
}
# fpc:::mergenormals(method = "predictive") with the same model universe in its cross-validation
mergenormals_predictive_m <- function(xdata, mc, cutoff, M) {
  G <- mc$G
  predvalues <- rep(1, G)
  for (q in G:2) predvalues[q] <- mixpredictive_m(xdata[mc$classification > 0, , drop = FALSE], G, q, M)$mean.pred
  Gopt <- max((1:G)[predvalues > cutoff])
  out <- mergenormals(xdata, mc, method = "demp", numberstop = Gopt)
  out$predvalues <- predvalues
  out$method <- "predictive"; out$cutoff <- cutoff
  out
}
for (rep in 1:8) {
  p <- c(2, 1, 2, 3)[rep %% 4 + 1]; n <- sample(50:70, 1); gc <- sample(3:4, 1); gm <- sample(2:(gc - 1), 1); M <- 4; seed <- sample(1:100000, 1)
  x <- mk(n, p, 3, 2.5)
  set.seed(seed); r <- mixpredictive_m(x, gc, gm, M)
  hd <- c(seed, n, p, gc, gm, M)
  add("mp", c(hd, 0, 0, flat(x)), r$mean.pred, 1e-9)
  for (l in 1:M) add("mp", c(hd, 1, l - 1, flat(x)), r$predcorr[l], 1e-9)
}
for (rep in 1:6) {
  p <- c(2, 1, 2)[rep %% 3 + 1]; n <- sample(50:70, 1); G <- sample(3:4, 1); M <- 4; seed <- sample(1:100000, 1); cutoff <- c(0.75, 0.5)[rep %% 2 + 1]
  x <- mk(n, p, 3, 3)
  mc <- Mclust(x, G = G, modelNames = modnames_for(x), verbose = FALSE)
  set.seed(seed); r <- mergenormals_predictive_m(x, mc, cutoff, M)
  hd <- c(seed, n, p, G, cutoff, M)
  for (q in 1:G) add("pr", c(hd, 0, q - 1, flat(x)), r$predvalues[q], 1e-9)
  add("pr", c(hd, 1, 0, flat(x)), length(r$clusternumbers), 0, 0)
  add("pr", c(hd, 2, 0, flat(x)), sum(r$mergedtonumbers * seq_along(r$mergedtonumbers)), 0, 0)
  add("pr", c(hd, 3, 0, flat(x)), sum(r$clustering * seq_along(r$clustering)), 0, 0)
}
emit("fpc_mixpred", c("fpc", "mclust"), list(cases))
